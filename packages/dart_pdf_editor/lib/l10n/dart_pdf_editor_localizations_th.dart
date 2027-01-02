// ignore_for_file: deprecated_member_use

// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'dart_pdf_editor_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Thai (`th`).
class DartPdfEditorLocalizationsTh extends DartPdfEditorLocalizations {
  DartPdfEditorLocalizationsTh([String locale = 'th']) : super(locale);

  @override
  String get textVerticalAlign => 'การจัดแนวแนวตั้ง';

  @override
  String get textAlignTop => 'จัดข้อความชิดบน';

  @override
  String get textAlignMiddle => 'จัดข้อความกึ่งกลางแนวตั้ง';

  @override
  String get textAlignBottom => 'จัดข้อความชิดล่าง';

  @override
  String get add => 'เพิ่ม';

  @override
  String get annotCaret => 'เครื่องหมายแทรก';

  @override
  String get annotCircle => 'วงกลม';

  @override
  String get annotFileAttachment => 'ไฟล์แนบ';

  @override
  String get annotFreeText => 'กล่องข้อความ';

  @override
  String get annotHighlight => 'ไฮไลต์';

  @override
  String get annotInk => 'หมึกวาด';

  @override
  String get annotLine => 'เส้น';

  @override
  String get annotLink => 'ลิงก์';

  @override
  String get annotPolygon => 'รูปหลายเหลี่ยม';

  @override
  String get annotPolyline => 'เส้นหลายส่วน';

  @override
  String get annotRedact => 'การปิดบังข้อมูล';

  @override
  String get annotSquare => 'สี่เหลี่ยม';

  @override
  String get annotSquiggly => 'เส้นหยัก';

  @override
  String get annotStamp => 'ตราประทับ';

  @override
  String get annotStrikeOut => 'ขีดฆ่า';

  @override
  String get annotText => 'โน้ต';

  @override
  String get notePopupKeepOpen => 'เปิดค้างไว้';

  @override
  String get annotUnderline => 'ขีดเส้นใต้';

  @override
  String get annotWidget => 'ช่องแบบฟอร์ม';

  @override
  String get apply => 'ใช้';

  @override
  String get bookmarkAdd => 'เพิ่มบุ๊กมาร์ก';

  @override
  String get bookmarkAddChild => 'เพิ่มบุ๊กมาร์กย่อย';

  @override
  String get bookmarkCollapse => 'ยุบ';

  @override
  String get bookmarkDelete => 'ลบบุ๊กมาร์ก';

  @override
  String get bookmarkEdit => 'แก้ไขบุ๊กมาร์ก';

  @override
  String get bookmarkEmpty => 'ไม่มีบุ๊กมาร์ก';

  @override
  String get bookmarkExpand => 'ขยาย';

  @override
  String get bookmarkExpandedByDefault => 'ขยายไว้ตามค่าเริ่มต้น';

  @override
  String get bookmarkNoDestination => 'ไม่มีปลายทาง';

  @override
  String get bookmarkPageFieldLabel => 'หน้า';

  @override
  String bookmarkPageLabel(int number) {
    return 'หน้า $number';
  }

  @override
  String bookmarkPageRangeHint(int count) {
    return '1-$count';
  }

  @override
  String get bookmarkTitle => 'บุ๊กมาร์ก';

  @override
  String get bookmarkTitleLabel => 'ชื่อ';

  @override
  String get bookmarkUntitled => 'ไม่มีชื่อ';

  @override
  String get cancel => 'ยกเลิก';

  @override
  String get clear => 'ล้าง';

  @override
  String get close => 'ปิด';

  @override
  String get colorApplyingChanges => 'กำลังปรับใช้การเปลี่ยนสี…';

  @override
  String get colorColorFormat => 'รูปแบบสี';

  @override
  String get colorColorTitle => 'สี';

  @override
  String colorColorsSelected(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'เลือก $count สี',
      one: 'เลือก $count สี',
    );
    return '$_temp0';
  }

  @override
  String get colorDocumentColors => 'สีในเอกสาร';

  @override
  String get colorFillColors => 'สีเติม';

  @override
  String get colorFind => 'ค้นหา';

  @override
  String get colorInDocument => 'ในเอกสาร';

  @override
  String get colorNoColorsFound => 'ยังไม่พบสี';

  @override
  String get colorNoPageContentColors => 'ไม่พบสีในเนื้อหาหน้า';

  @override
  String get colorPalette => 'จานสี';

  @override
  String get colorPickColor => 'เลือกสี';

  @override
  String get colorProcessingTitle => 'การประมวลผลสี';

  @override
  String get colorRecent => 'ล่าสุด';

  @override
  String get colorReplace => 'แทนที่';

  @override
  String get colorReplaceWithTransparent => 'แทนที่ด้วยความโปร่งใส';

  @override
  String get colorScanning => 'กำลังสแกน…';

  @override
  String colorScanningProgress(int progress, int total) {
    return 'กำลังสแกน $progress / $total';
  }

  @override
  String colorSelectedPages(int count) {
    return 'หน้าที่เลือก ($count)';
  }

  @override
  String get colorStrokeColors => 'สีเส้น';

  @override
  String get colorTolerance => 'ความคลาดเคลื่อน';

  @override
  String get colorTransparent => 'โปร่งใส';

  @override
  String get colorWholeDocument => 'ทั้งเอกสาร';

  @override
  String get compareAdded => 'เพิ่ม';

  @override
  String get compareAfter => 'หลัง';

  @override
  String get compareAlignAllPages => 'ใช้กับทุกหน้า';

  @override
  String get compareAlignAutomatic => 'อัตโนมัติ';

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

    return 'ขนาด $scaleString% เลื่อน $distanceString มม.';
  }

  @override
  String get compareAllHidden => 'ซ่อนการเปลี่ยนแปลงทั้งหมดอยู่';

  @override
  String get compareBefore => 'ก่อน';

  @override
  String compareChangeCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count การเปลี่ยนแปลง',
      one: '1 การเปลี่ยนแปลง',
    );
    return '$_temp0';
  }

  @override
  String get compareChanged => 'เปลี่ยนแปลง';

  @override
  String get compareChangeList => 'รายการการเปลี่ยนแปลง';

  @override
  String compareChangePosition(int current, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count การเปลี่ยนแปลง',
      one: '1 การเปลี่ยนแปลง',
    );
    return '$current / $_temp0';
  }

  @override
  String get compareComparing => 'กำลังเปรียบเทียบ…';

  @override
  String get compareEmptyLabel => '(ว่าง)';

  @override
  String compareFailedPage(int page) {
    return 'เปรียบเทียบหน้า $page ไม่ได้';
  }

  @override
  String get compareLineUp => 'จัดแผ่นให้ตรงกัน';

  @override
  String get compareMoveLeft => 'ย้ายไปทางซ้าย';

  @override
  String get compareMoveRight => 'ย้ายไปทางขวา';

  @override
  String get compareNextChange => 'การเปลี่ยนแปลงถัดไป';

  @override
  String get compareNoChanges => 'ไม่มีการเปลี่ยนแปลง';

  @override
  String get compareNoDifferences => 'ไม่มีความแตกต่างระหว่างเอกสารทั้งสอง';

  @override
  String get compareOverlay => 'ซ้อนทับ';

  @override
  String comparePageAdded(int page) {
    return 'เพิ่มหน้า $page';
  }

  @override
  String comparePageHeader(int page) {
    return 'หน้า $page';
  }

  @override
  String comparePageOnlyBefore(int page) {
    return 'หน้า $page มีเฉพาะในเอกสาร “ก่อน”';
  }

  @override
  String comparePageRemoved(int page) {
    return 'ลบหน้า $page ออก';
  }

  @override
  String comparePickNew(int number) {
    return 'จุดที่ $number จาก 2: แตะมุมเดียวกันใน “หลัง”';
  }

  @override
  String comparePickOld(int number) {
    return 'จุดที่ $number จาก 2: แตะมุมที่เห็นชัดใน “ก่อน”';
  }

  @override
  String get comparePickPoints => 'เลือกสองจุด';

  @override
  String get comparePointsDoNotFit =>
      'จุดเหล่านี้ทำให้แผ่นงานไม่ตรงกัน เลือกสองตำแหน่งเดียวกันบนทั้งสองแผ่น โดยให้อยู่ห่างกัน';

  @override
  String get comparePreviousChange => 'การเปลี่ยนแปลงก่อนหน้า';

  @override
  String get compareRemoved => 'ลบออก';

  @override
  String get compareSideBySide => 'เทียบเคียงกัน';

  @override
  String get compareSwap => 'สลับก่อนและหลัง';

  @override
  String get compareUnchanged => 'ไม่เปลี่ยนแปลง';

  @override
  String get copy => 'คัดลอก';

  @override
  String get cut => 'ตัด';

  @override
  String get delete => 'ลบ';

  @override
  String get done => 'เสร็จสิ้น';

  @override
  String get edit => 'แก้ไข';

  @override
  String get editorViewAuthorNameTitle => 'ชื่อผู้เขียน';

  @override
  String get lineStyleDashDot => 'เส้นประจุด';

  @override
  String get lineStyleDashed => 'เส้นประ';

  @override
  String get lineStyleDotted => 'เส้นจุด';

  @override
  String get lineStyleSolid => 'เส้นทึบ';

  @override
  String get measCalibrate => 'ปรับเทียบ';

  @override
  String get measCalibrateScale => 'ปรับเทียบมาตราส่วน';

  @override
  String get measDepthLabel => 'ความลึก: ';

  @override
  String get measKindAngle => 'มุม';

  @override
  String get measKindArc => 'ส่วนโค้ง';

  @override
  String get measKindArea => 'พื้นที่';

  @override
  String get measKindCount => 'จำนวน';

  @override
  String get measKindLength => 'ความยาว';

  @override
  String get measKindNetArea => 'พื้นที่สุทธิ';

  @override
  String get measKindPerimeter => 'เส้นรอบรูป';

  @override
  String get measKindSlope => 'ความชัน';

  @override
  String get measKindVolume => 'ปริมาตร';

  @override
  String get measLineRepresents => 'เส้นที่คุณวาดแทน:';

  @override
  String get measMeasure => 'วัด';

  @override
  String get measThisPage => 'หน้านี้';

  @override
  String get measAllUnscaled => 'ทุกหน้าที่ยังไม่มีมาตราส่วน';

  @override
  String get measSetScale => 'ตั้งมาตราส่วนการวัด';

  @override
  String get measSetScaleButton => 'ตั้งมาตราส่วน';

  @override
  String get measVolumeDepth => 'ความลึกของปริมาตร';

  @override
  String get measCustomValueTitle => 'ค่าการวัด';

  @override
  String get menuAddNode => 'เพิ่มจุด';

  @override
  String get menuEditMeasurementValue => 'แก้ไขค่าการวัด';

  @override
  String get menuAddLeader => 'เพิ่มเส้นชี้';

  @override
  String menuApplyAnnotationsToPagesTitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'ใช้คำอธิบายประกอบกับหน้า',
      one: 'ใช้คำอธิบายประกอบกับหน้า',
    );
    return '$_temp0';
  }

  @override
  String get menuApplyToPages => 'ใช้กับหน้า…';

  @override
  String get propLeader => 'เส้นชี้';

  @override
  String get propOutlineWidth => 'ความหนาเส้นขอบ';

  @override
  String get menuRotateSelection => 'หมุนรอบจุดกึ่งกลางของส่วนที่เลือก…';

  @override
  String get menuRotateEach => 'หมุนคำอธิบายประกอบแต่ละรายการ…';

  @override
  String get rotationAngleTitle => 'การหมุน (องศา ทวนเข็มนาฬิกา)';

  @override
  String get menuGroup => 'จัดกลุ่ม';

  @override
  String get menuUngroup => 'ยกเลิกการจัดกลุ่ม';

  @override
  String get menuBringToFront => 'นำมาไว้ด้านหน้า';

  @override
  String get menuCheck => 'ทำเครื่องหมาย';

  @override
  String get menuChooseValue => 'เลือกค่า…';

  @override
  String get menuClearCheck => 'ล้างเครื่องหมาย';

  @override
  String get menuConvertToCheckBox => 'แปลงเป็นช่องทำเครื่องหมาย';

  @override
  String get menuConvertToImageButton => 'แปลงเป็นปุ่มรูปภาพ';

  @override
  String get menuConvertToTextField => 'แปลงเป็นช่องข้อความ';

  @override
  String get menuDeleteField => 'ลบช่อง';

  @override
  String get menuEditValue => 'แก้ไขค่า…';

  @override
  String get menuFieldName => 'ชื่อช่อง';

  @override
  String get menuFieldValue => 'ค่าของช่อง';

  @override
  String get menuFlattenForm => 'รวมแบบฟอร์ม';

  @override
  String get menuLock => 'ล็อก';

  @override
  String get menuUnlock => 'ปลดล็อก';

  @override
  String get menuRecolour => 'เปลี่ยนสี…';

  @override
  String get menuSaveAsImage => 'บันทึกเป็นรูปภาพ…';

  @override
  String get menuRemoveNode => 'นำจุดออก';

  @override
  String get menuRemoveLeader => 'นำเส้นชี้ออก';

  @override
  String get menuAddNoteHere => 'เพิ่มบันทึกที่นี่';

  @override
  String get menuEditLink => 'แก้ไขลิงก์…';

  @override
  String get menuRemoveLink => 'ลบลิงก์';

  @override
  String get linkEditDialogTitle => 'แก้ไขลิงก์';

  @override
  String get menuSaveToStamps => 'บันทึกไปยังตราประทับ';

  @override
  String get menuSetAsDefaultStyle => 'ตั้งเป็นสไตล์เริ่มต้น';

  @override
  String get menuRename => 'เปลี่ยนชื่อ…';

  @override
  String get menuSelectOption => 'เลือกตัวเลือก';

  @override
  String get menuSendToBack => 'ส่งไปไว้ด้านหลัง';

  @override
  String get menuSetImage => 'ตั้งรูปภาพ…';

  @override
  String get menuTextStyle => 'สไตล์ข้อความ…';

  @override
  String get none => 'ไม่มี';

  @override
  String get ok => 'ตกลง';

  @override
  String get overlayColor => 'สี';

  @override
  String get overlayEditText => 'แก้ไขข้อความ';

  @override
  String get overlayFont => 'ฟอนต์';

  @override
  String get overlayLarger => 'ใหญ่ขึ้น';

  @override
  String get overlayMore => 'เพิ่มเติม';

  @override
  String get overlayNote => 'โน้ต';

  @override
  String get overlaySmaller => 'เล็กลง';

  @override
  String get overlayStampText => 'ข้อความตราประทับ';

  @override
  String get linkDialogTitle => 'เพิ่มลิงก์';

  @override
  String get linkKindWeb => 'ที่อยู่เว็บ';

  @override
  String get linkKindPage => 'หน้าในเอกสาร';

  @override
  String get linkUrlLabel => 'URL';

  @override
  String get linkPageLabel => 'หมายเลขหน้า';

  @override
  String get toolLink => 'ลิงก์';

  @override
  String get overlayUnderline => 'ขีดเส้นใต้';

  @override
  String pageRangeErrorBounds(int count) {
    return 'ป้อนหน้าระหว่าง 1 ถึง $count';
  }

  @override
  String get pageRangeErrorOrder => 'หน้าสุดท้ายต้องไม่อยู่ก่อนหน้าแรก';

  @override
  String get pageRangeFrom => 'จาก';

  @override
  String pageRangePageCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count หน้า',
      one: '1 หน้า',
    );
    return '$_temp0';
  }

  @override
  String get pageRangeTo => 'ถึง';

  @override
  String get panelDragToMovePanel => 'ลากเพื่อย้ายแผง';

  @override
  String get paste => 'วาง';

  @override
  String get propAlign => 'จัดแนว';

  @override
  String get propAlignCenter => 'จัดกึ่งกลาง';

  @override
  String get propAlignLeft => 'จัดชิดซ้าย';

  @override
  String get propAlignRight => 'จัดชิดขวา';

  @override
  String propAnnotationCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count คำอธิบายประกอบ',
      one: '$count คำอธิบายประกอบ',
    );
    return '$_temp0';
  }

  @override
  String get propAuthor => 'ผู้เขียน';

  @override
  String get propAutoSize => 'ปรับขนาดอัตโนมัติ';

  @override
  String get propBold => 'ตัวหนา';

  @override
  String get propBoldLetter => 'B';

  @override
  String get propBundledFont => 'ฟอนต์ที่มาพร้อมกัน';

  @override
  String get propCallout => 'คำบรรยาย';

  @override
  String get propCharSpacing => 'ระยะห่างอักขระ';

  @override
  String get propColor => 'สี';

  @override
  String get propColour => 'สี';

  @override
  String get propContents => 'เนื้อหา';

  @override
  String get propCornerRadius => 'รัศมีมุม';

  @override
  String get propEditsApplyToAll =>
      'การแก้ไขมีผลกับคำอธิบายประกอบที่เข้ากันได้ทั้งหมด';

  @override
  String get propFieldName => 'ชื่อช่อง';

  @override
  String get propFieldTypeCheckBox => 'ช่องทำเครื่องหมาย';

  @override
  String get propFieldTypeComboBox => 'กล่องคอมโบ';

  @override
  String get propFieldTypeImageButton => 'ปุ่มรูปภาพ';

  @override
  String get propFieldTypeListBox => 'กล่องรายการ';

  @override
  String get propFieldTypeRadioGroup => 'กลุ่มปุ่มตัวเลือก';

  @override
  String get propFieldTypeSignature => 'ลายเซ็น';

  @override
  String get propFieldTypeText => 'ช่องข้อความ';

  @override
  String propFieldTypeTooltip(String type) {
    return 'ประเภทช่อง: $type';
  }

  @override
  String get propFieldTypeUnknown => 'ช่องที่ไม่รู้จัก';

  @override
  String get propFill => 'สีเติม';

  @override
  String get propFont => 'ฟอนต์';

  @override
  String get propFontSubsetTooltip =>
      'ฟอนต์นี้เป็นชุดย่อย - พิมพ์ได้เฉพาะอักขระที่ใช้อยู่แล้วในเอกสารเท่านั้น';

  @override
  String get propFontWidth => 'ความกว้างฟอนต์';

  @override
  String get propGeometryHeight => 'H';

  @override
  String get propGeometryWidth => 'W';

  @override
  String get propGeometryX => 'X';

  @override
  String get propGeometryY => 'Y';

  @override
  String get propItalic => 'ตัวเอียง';

  @override
  String get propItalicLetter => 'I';

  @override
  String get propLimitedCharacters => 'อักขระจำกัด';

  @override
  String get propLineEnd => 'ปลายเส้น';

  @override
  String get propLineEndingButt => 'ตัดตรง';

  @override
  String get propLineEndingCircle => 'วงกลม';

  @override
  String get propLineEndingClosedArrow => 'ลูกศรทึบ';

  @override
  String get propLineEndingClosedArrowRev => 'ลูกศรทึบ (กลับด้าน)';

  @override
  String get propLineEndingDiamond => 'สี่เหลี่ยมข้าวหลามตัด';

  @override
  String get propLineEndingOpenArrow => 'ลูกศรเปิด';

  @override
  String get propLineEndingOpenArrowRev => 'ลูกศรเปิด (กลับด้าน)';

  @override
  String get propLineEndingSlash => 'ขีดเฉียง';

  @override
  String get propLineEndingSquare => 'สี่เหลี่ยม';

  @override
  String get propLineSpacing => 'ระยะห่างบรรทัด';

  @override
  String get propLineStart => 'ต้นเส้น';

  @override
  String get propLineType => 'ชนิดเส้น';

  @override
  String get propRegion => 'พื้นที่ที่ทำเครื่องหมาย';

  @override
  String get propRegionPolygon => 'รูปหลายเหลี่ยม';

  @override
  String get propRegionCloud => 'ก้อนเมฆ';

  @override
  String get propLoadFont => 'โหลดฟอนต์…';

  @override
  String get propLoadFontSubtitle => 'ไฟล์ TTF หรือ OTF';

  @override
  String get propMoreColors => 'สีเพิ่มเติม…';

  @override
  String get propMultiline => 'หลายบรรทัด';

  @override
  String get propNoFill => 'ไม่มีสีเติม';

  @override
  String get propNoFontsFound => 'ไม่พบฟอนต์';

  @override
  String get propNoOutline => 'ไม่มีเส้นขอบ';

  @override
  String get propOpacity => 'ความทึบแสง';

  @override
  String get propOutline => 'เส้นขอบ';

  @override
  String get propPageLabel => 'หน้า';

  @override
  String propPageNumber(int number) {
    return 'หน้า $number';
  }

  @override
  String get propPropertiesTitle => 'คุณสมบัติ';

  @override
  String get propRecentlyUsed => 'ใช้ล่าสุด';

  @override
  String get propScale => 'มาตราส่วน';

  @override
  String get propSearchFonts => 'ค้นหาฟอนต์';

  @override
  String get propSectionAllFonts => 'ฟอนต์ทั้งหมด';

  @override
  String get propSectionAppearance => 'ลักษณะที่ปรากฏ';

  @override
  String get propSectionContent => 'เนื้อหา';

  @override
  String get propSectionComments => 'ความคิดเห็น';

  @override
  String get propSectionFormField => 'ช่องแบบฟอร์ม';

  @override
  String get propSectionInThisDocument => 'ในเอกสารนี้';

  @override
  String get propSectionPositionSize => 'ตำแหน่งและขนาด (pt)';

  @override
  String get propSectionSelection => 'การเลือก';

  @override
  String get propSectionText => 'ข้อความ';

  @override
  String get propSelectAnnotationPrompt =>
      'เลือกคำอธิบายประกอบเพื่อดูคุณสมบัติ';

  @override
  String get propSize => 'ขนาด';

  @override
  String get propStandardPdfFont => 'ฟอนต์ PDF มาตรฐาน';

  @override
  String get propStroke => 'เส้น';

  @override
  String get propStyle => 'สไตล์';

  @override
  String get propSystemFont => 'ฟอนต์ระบบ';

  @override
  String get propType => 'ประเภท';

  @override
  String get propUnderline => 'ขีดเส้นใต้';

  @override
  String get propVaries => 'แตกต่างกัน';

  @override
  String get redo => 'ทำซ้ำ';

  @override
  String get reflowNoContent => 'ไม่มีเนื้อหาที่ดึงได้';

  @override
  String reflowPageLabel(int number) {
    return 'หน้า $number';
  }

  @override
  String get reflowSaveOrShare => 'บันทึกหรือแชร์';

  @override
  String get reflowViewFigure => 'ดูรูปภาพ';

  @override
  String get remove => 'นำออก';

  @override
  String get rename => 'เปลี่ยนชื่อ';

  @override
  String get reset => 'รีเซ็ต';

  @override
  String get save => 'บันทึก';

  @override
  String get sbarActionJavaScript => 'JavaScript';

  @override
  String sbarActionPage(int page) {
    return 'หน้า $page';
  }

  @override
  String get sbarCallout => 'คำบรรยาย';

  @override
  String get sbarFieldButton => 'ช่องปุ่ม';

  @override
  String get sbarFieldChoice => 'ช่องตัวเลือก';

  @override
  String get sbarFieldGeneric => 'ช่องแบบฟอร์ม';

  @override
  String get sbarFieldSignature => 'ช่องลายเซ็น';

  @override
  String get sbarFieldText => 'ช่องข้อความ';

  @override
  String get sbarStateAccepted => 'ยอมรับแล้ว';

  @override
  String get sbarStateCancelled => 'ยกเลิกแล้ว';

  @override
  String get sbarStateMarked => 'ทำเครื่องหมายแล้ว';

  @override
  String get sbarStateRejected => 'ปฏิเสธแล้ว';

  @override
  String get sbarStateResolved => 'แก้ไขแล้ว';

  @override
  String get sbarStateUnmarked => 'ยกเลิกเครื่องหมายแล้ว';

  @override
  String get searchAnnotations => 'ค้นหาคำอธิบายประกอบ';

  @override
  String get searchClearSearch => 'ล้างการค้นหา';

  @override
  String get searchEmptyHint =>
      'ค้นหาในเอกสารเพื่อแสดงรายการที่ตรงกันทั้งหมดที่นี่';

  @override
  String get searchMatchCase => 'ตรงตามตัวพิมพ์';

  @override
  String searchMatchCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count รายการที่ตรงกัน',
      one: '1 รายการที่ตรงกัน',
    );
    return '$_temp0';
  }

  @override
  String get searchNextMatch => 'รายการถัดไป';

  @override
  String searchNoMatches(String query) {
    return 'ไม่มีรายการที่ตรงกับ “$query”';
  }

  @override
  String searchPageHeader(int page) {
    return 'หน้า $page';
  }

  @override
  String get searchPreviousMatch => 'รายการก่อนหน้า';

  @override
  String get searchRegex => 'นิพจน์ทั่วไป';

  @override
  String get searchReplace => 'แทนที่';

  @override
  String get searchReplaceAll => 'แทนที่ทั้งหมด';

  @override
  String get searchReplaceHint => 'แทนที่ด้วย';

  @override
  String get searchReplaceNotTargetable =>
      'ไม่สามารถแทนที่รายการที่ตรงกันนี้เพียงรายการเดียว — ใช้ “แทนที่ทั้งหมด” หรือแก้ไขด้วยเครื่องมือเนื้อหา';

  @override
  String searchReplaced(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'แทนที่แล้ว $count รายการ',
      one: 'แทนที่แล้ว 1 รายการ',
      zero: 'ไม่ได้แทนที่รายการใด',
    );
    return '$_temp0';
  }

  @override
  String get searchRedact => 'ทำเครื่องหมายเพื่อปกปิด';

  @override
  String get searchRedactMark => 'ทำเครื่องหมาย';

  @override
  String get searchRedactMarkAll => 'ทำเครื่องหมายทั้งหมด';

  @override
  String get searchRedactHint => 'ตรวจทานเครื่องหมายได้จนกว่าจะใช้การปกปิด';

  @override
  String searchRedactMarked(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'ทำเครื่องหมายเพื่อปกปิดแล้ว $count รายการ',
      one: 'ทำเครื่องหมายเพื่อปกปิดแล้ว 1 รายการ',
      zero: 'ทำเครื่องหมายไว้แล้ว',
    );
    return '$_temp0';
  }

  @override
  String get searchResultsTitle => 'ผลการค้นหา';

  @override
  String get searchWholeWord => 'ทั้งคำ';

  @override
  String get shellControls => 'การควบคุม';

  @override
  String get shellDefaultAuthor => 'ผู้เขียนเริ่มต้น…';

  @override
  String get formXfaUnsupportedNotice =>
      'แบบฟอร์มนี้ใช้ XFA ซึ่งกรอกที่นี่ไม่ได้ จึงไม่แสดงช่องต่างๆ โปรดเปิดในแอปที่รองรับแบบฟอร์ม XFA เพื่อกรอก';

  @override
  String get shellHighlightFormFields => 'ไฮไลต์ช่องแบบฟอร์ม';

  @override
  String get shellKeyboardShortcutsMenu => 'แป้นพิมพ์ลัด…';

  @override
  String get shellKeyboardShortcutsTitle => 'แป้นพิมพ์ลัด';

  @override
  String get shellShortcutsSearchHint => 'ค้นหาแป้นพิมพ์ลัด';

  @override
  String shellShortcutsNoMatches(String query) {
    return 'ไม่มีแป้นพิมพ์ลัดที่ตรงกับ “$query”';
  }

  @override
  String get shellShortcutGroupSelect => 'เลือก';

  @override
  String get shellShortcutGroupMarkup => 'มาร์กอัป';

  @override
  String get shellShortcutGroupDraw => 'วาด';

  @override
  String get shellShortcutGroupShapes => 'รูปทรง';

  @override
  String get shellShortcutGroupInsert => 'แทรก';

  @override
  String get shellShortcutGroupMeasure => 'วัด';

  @override
  String get shellShortcutGroupEdit => 'แก้ไข';

  @override
  String get shellNotSet => 'ไม่ได้ตั้งค่า';

  @override
  String get shellPageColor => 'สีหน้า…';

  @override
  String get shellPageGrid => 'ตารางหน้า';

  @override
  String get shellViewPages => 'หน้า';

  @override
  String get shellPanelAnnotations => 'คำอธิบายประกอบ';

  @override
  String get shellPanelBookmarks => 'บุ๊กมาร์ก';

  @override
  String get shellPanelPages => 'หน้า';

  @override
  String get shellPanelProperties => 'คุณสมบัติ';

  @override
  String get shellPanelSearchResults => 'ผลการค้นหา';

  @override
  String get shellPanels => 'แผง';

  @override
  String get shellPressAKey => 'กดปุ่ม';

  @override
  String get shellPressLetterKeyHint => 'กดปุ่มตัวอักษร หรือ Delete เพื่อล้าง';

  @override
  String get shellReflow => 'จัดเรียงใหม่';

  @override
  String get shellReflowText => 'จัดเรียงข้อความใหม่';

  @override
  String get shellResetZoom => 'รีเซ็ตการซูม';

  @override
  String get shellSectionShell => 'เชลล์';

  @override
  String get shellSectionView => 'มุมมอง';

  @override
  String get shellSettings => 'การตั้งค่า';

  @override
  String get shellShowAnnotations => 'แสดงคำอธิบายประกอบ';

  @override
  String get shellShowScrollbarChapters => 'แสดงบทบนแถบเลื่อน';

  @override
  String get shellTwoPageView => 'มุมมองสองหน้า';

  @override
  String get shellTwoPageCover => 'แสดงหน้าปกแยกต่างหาก';

  @override
  String get shellTabHere => 'แท็บที่นี่';

  @override
  String get shellUnbound => 'ไม่ได้กำหนด';

  @override
  String get shellZoom => 'ซูม';

  @override
  String sidebarByAuthor(String author) {
    return 'โดย $author';
  }

  @override
  String get sidebarCancelSelection => 'ยกเลิกการเลือก';

  @override
  String get sidebarClearSearch => 'ล้างการค้นหา';

  @override
  String get sidebarFilter => 'กรองคำอธิบายประกอบ';

  @override
  String get sidebarFilterType => 'ประเภท';

  @override
  String get sidebarFilterAuthor => 'ผู้เขียน';

  @override
  String get sidebarFilterClear => 'ล้างตัวกรอง';

  @override
  String get sidebarDeleteSelected => 'ลบที่เลือก';

  @override
  String get sidebarDeleteSignature => 'ลบลายเซ็น';

  @override
  String get sidebarLockAnnotation => 'ล็อก';

  @override
  String get sidebarUnlockAnnotation => 'ปลดล็อก';

  @override
  String get sidebarMore => 'เพิ่มเติม';

  @override
  String get sidebarNoAnnotations => 'ไม่มีคำอธิบายประกอบ';

  @override
  String get sidebarNoMatchingAnnotations => 'ไม่มีคำอธิบายประกอบที่ตรงกัน';

  @override
  String sidebarPageHeader(int number) {
    return 'หน้า $number';
  }

  @override
  String get sidebarRemoveSignatureBody =>
      'การดำเนินการนี้จะนำลายเซ็นดิจิทัลออกจากเอกสาร คุณสามารถเลิกทำได้';

  @override
  String sidebarRemoveSignatureBodyNamed(String name) {
    return 'การดำเนินการนี้จะนำลายเซ็นดิจิทัลโดย \"$name\" ออกจากเอกสาร คุณสามารถเลิกทำได้';
  }

  @override
  String get sidebarRemoveSignatureTitle => 'นำลายเซ็นออกหรือไม่';

  @override
  String get sidebarReopen => 'เปิดใหม่';

  @override
  String get sidebarReply => 'ตอบกลับ';

  @override
  String get sidebarResolve => 'แก้ไข';

  @override
  String get sidebarSearchHint => 'ค้นหาคำอธิบายประกอบ';

  @override
  String sidebarSelectedCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'เลือก $count รายการ',
      one: 'เลือก $count รายการ',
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
  String get sidebarWriteReplyHint => 'เขียนคำตอบ…';

  @override
  String get markupsTitle => 'รายการมาร์กอัป';

  @override
  String get markupsSearchHint => 'ค้นหามาร์กอัป';

  @override
  String get markupsEmpty => 'ยังไม่มีมาร์กอัป';

  @override
  String get markupsNoMatches => 'ไม่มีมาร์กอัปที่ตรงกัน';

  @override
  String markupsCount(int shown, int total) {
    return '$shown จาก $total';
  }

  @override
  String get markupsReading => 'กำลังอ่านมาร์กอัป…';

  @override
  String get markupsSubject => 'หัวเรื่อง';

  @override
  String get markupsPageLabel => 'ป้ายกำกับหน้า';

  @override
  String get markupsComment => 'ความคิดเห็น';

  @override
  String get markupsStatus => 'สถานะ';

  @override
  String get markupsMeasurement => 'การวัด';

  @override
  String get markupsReplies => 'การตอบกลับ';

  @override
  String get markupsLocked => 'ล็อกอยู่';

  @override
  String get markupsCreated => 'สร้างเมื่อ';

  @override
  String get markupsModified => 'แก้ไขเมื่อ';

  @override
  String get markupsValue => 'ค่า';

  @override
  String get markupsUnit => 'หน่วย';

  @override
  String get markupsCurrentPage => 'หน้าปัจจุบัน';

  @override
  String get markupsSort => 'เรียงลำดับ';

  @override
  String get markupsSortAscending => 'น้อยไปมาก';

  @override
  String get markupsSortDescending => 'มากไปน้อย';

  @override
  String get markupsSetStatus => 'ตั้งสถานะ';

  @override
  String get markupsExport => 'ส่งออก CSV';

  @override
  String markupsExportShown(int count) {
    return 'มาร์กอัปที่แสดง ($count)';
  }

  @override
  String markupsExportAll(int count) {
    return 'มาร์กอัปทั้งหมด ($count)';
  }

  @override
  String get sigTitle => 'ลายเซ็น';

  @override
  String get sigUseTrackpad => 'ใช้แทร็กแพด';

  @override
  String get sigTrackpadHint =>
      'วาดบนแทร็กแพดด้วยนิ้วเดียว กดปุ่มใดก็ได้เมื่อเสร็จ';

  @override
  String get signIdCreate => 'สร้าง';

  @override
  String get signIdEmail => 'อีเมล (ไม่บังคับ)';

  @override
  String get signIdName => 'ชื่อ';

  @override
  String get signIdNameHint => 'ชื่อของคุณตามที่ควรปรากฏบนลายเซ็น';

  @override
  String get signIdNameRequired => 'ป้อนชื่อ';

  @override
  String get signIdOrganization => 'องค์กร (ไม่บังคับ)';

  @override
  String get signIdSelfSignedInfo =>
      'การดำเนินการนี้จะสร้างข้อมูลระบุตัวตนที่ลงนามด้วยตนเอง ลายเซ็นจะแสดงเป็น \"ลงนามแล้ว ไม่ทราบความถูกต้อง\" ใน Adobe Acrobat และโปรแกรมอ่านอื่น ๆ - เหมือนกับ ID ที่ลงนามด้วยตนเองของโปรแกรมเหล่านั้น เครื่องหมายถูกสีเขียวต้องใช้ CA ที่ได้รับความไว้วางใจแบบสาธารณะและเสียค่าใช้จ่าย';

  @override
  String get signIdTitle => 'สร้างข้อมูลระบุตัวตนสำหรับลงนาม';

  @override
  String get stampBox => 'กล่อง';

  @override
  String get stampCircle => 'วงกลม';

  @override
  String get stampCustomCaption => 'ตราประทับกำหนดเอง';

  @override
  String get stampDateFormat => 'รูปแบบวันที่';

  @override
  String get stampDeleteComponent => 'ลบส่วนประกอบที่เลือก';

  @override
  String get stampDeleteStamp => 'ลบตราประทับ';

  @override
  String get stampEditStamp => 'แก้ไขตราประทับ';

  @override
  String get stampExport => 'ส่งออก…';

  @override
  String get stampFieldDate => 'วันที่';

  @override
  String get stampFieldDateTime => 'วันที่และเวลา';

  @override
  String get stampFieldTime => 'เวลา';

  @override
  String get stampFieldUsername => 'ชื่อผู้ใช้';

  @override
  String get stampFont => 'ฟอนต์';

  @override
  String get stampFontBold => 'ตัวหนา';

  @override
  String get stampFontItalic => 'ตัวเอียง';

  @override
  String get stampHeight => 'ความสูง';

  @override
  String get stampImage => 'รูปภาพ';

  @override
  String get stampImport => 'นำเข้า…';

  @override
  String get stampInsertField => 'แทรกช่อง';

  @override
  String get stampMoreColors => 'สีเพิ่มเติม…';

  @override
  String get stampNewStamp => 'ตราประทับใหม่…';

  @override
  String get stampNewStampTitle => 'ตราประทับใหม่';

  @override
  String get stampSavedToCollection => 'บันทึกไปยังตราประทับแล้ว';

  @override
  String get stampSelectTextToEdit => 'เลือกข้อความเพื่อแก้ไข';

  @override
  String get stampSelectedText => 'ข้อความที่เลือก';

  @override
  String get stampSignature => 'ลายเซ็น';

  @override
  String get stampStamps => 'ตราประทับ';

  @override
  String get stampText => 'ข้อความ';

  @override
  String get stampTime12Hour => '12 ชม.';

  @override
  String get stampTime24Hour => '24 ชม.';

  @override
  String get stampTimeFormat => 'รูปแบบเวลา';

  @override
  String get stampWidth => 'ความกว้าง';

  @override
  String get takeoffArea => 'พื้นที่';

  @override
  String get takeoffCount => 'จำนวน';

  @override
  String get takeoffEmpty => 'ยังไม่มีการวัด';

  @override
  String takeoffGroupCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count กลุ่ม',
      one: '$count กลุ่ม',
    );
    return '$_temp0';
  }

  @override
  String takeoffItemCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count รายการ',
      one: '$count รายการ',
    );
    return '$_temp0';
  }

  @override
  String get takeoffLength => 'ความยาว';

  @override
  String get takeoffTitle => 'การถอดปริมาณ';

  @override
  String get tbAddInkAnnotation => 'เพิ่มคำอธิบายประกอบหมึกวาด';

  @override
  String get tbAlign => 'จัดแนว';

  @override
  String get tbAlignBottom => 'จัดชิดล่าง';

  @override
  String get tbAlignHorizontalCenters => 'จัดกึ่งกลางแนวนอน';

  @override
  String get tbAlignLeft => 'จัดชิดซ้าย';

  @override
  String get tbAlignRight => 'จัดชิดขวา';

  @override
  String get tbAlignTop => 'จัดชิดบน';

  @override
  String get tbAlignVerticalCenters => 'จัดกึ่งกลางแนวตั้ง';

  @override
  String get tbAnnotationsFlattened => 'รวมคำอธิบายประกอบเข้ากับหน้าแล้ว';

  @override
  String get tbApplyRedactionsMessage =>
      'เนื้อหาที่ทำเครื่องหมายไว้จะถูกลบออกจากเอกสารอย่างถาวร การดำเนินการนี้ไม่สามารถเลิกทำได้';

  @override
  String get tbApplyRedactionsTitle => 'ใช้การปิดบังข้อมูลหรือไม่';

  @override
  String get tbApplyRedactionsTooltip =>
      'ใช้การปิดบังข้อมูล (ไม่สามารถย้อนกลับได้)';

  @override
  String get tbFindToRedact => 'ค้นหาข้อความที่จะปกปิด';

  @override
  String get tbAutosizeTextBox => 'ปรับขนาดกล่องข้อความอัตโนมัติ (Alt+Z)';

  @override
  String get tbAutosizeTextFont => 'ปรับแบบอักษรให้พอดีกับกล่องข้อความ';

  @override
  String get tbCalibrateScaleHint =>
      'วาดเส้นที่ทราบความยาวเพื่อปรับเทียบมาตราส่วน';

  @override
  String get tbCharSpacing => 'ระยะห่างอักขระ';

  @override
  String get tbCheckBoxOption => 'ช่องทำเครื่องหมาย';

  @override
  String get tbCheckMarksOnDocument => 'เครื่องหมายถูกบนเอกสาร';

  @override
  String get tbCropImage => 'ครอบตัดรูปภาพ';

  @override
  String get tbCroppingImage => 'กำลังครอบตัดรูปภาพ';

  @override
  String get tbCropApply => 'ใช้การครอบตัด';

  @override
  String get tbCropCancel => 'ยกเลิกการครอบตัด';

  @override
  String get tbCropReset => 'รีเซ็ตการครอบตัด';

  @override
  String get tbColorLabel => 'สี';

  @override
  String get tbColorProcessingTooltip =>
      'การประมวลผลสี - ค้นหาและแทนที่สีในเนื้อหาหน้า';

  @override
  String tbColorsReplaced(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'แทนที่ $count สีแล้ว',
      one: 'แทนที่ 1 สีแล้ว',
      zero: 'ไม่พบสีที่ตรงกัน',
    );
    return '$_temp0';
  }

  @override
  String get tbConvertToCheckBox => 'แปลงเป็นช่องทำเครื่องหมาย';

  @override
  String get tbConvertToImageButton => 'แปลงเป็นปุ่มรูปภาพ';

  @override
  String get tbConvertToTextField => 'แปลงเป็นช่องข้อความ';

  @override
  String get tbCornerRadius => 'รัศมีมุม';

  @override
  String tbDeleteAnnotations(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'ลบคำอธิบายประกอบ $count รายการ',
      one: 'ลบคำอธิบายประกอบ',
    );
    return '$_temp0';
  }

  @override
  String get tbDeleteElement => 'ลบองค์ประกอบ';

  @override
  String get tbDeleteField => 'ลบช่อง';

  @override
  String get tbDiscardDrawing => 'ทิ้งภาพวาด';

  @override
  String get tbDistributeHorizontally => 'กระจายในแนวนอน';

  @override
  String get tbDistributeVertically => 'กระจายในแนวตั้ง';

  @override
  String get tbDrawNewSignature => 'วาดลายเซ็นใหม่…';

  @override
  String get tbEditAnnotationText => 'แก้ไขข้อความคำอธิบายประกอบ';

  @override
  String get tbEditTextStyle => 'แก้ไขข้อความและสไตล์';

  @override
  String get tbElement => 'องค์ประกอบ';

  @override
  String get tbEraserSize => 'ขนาดยางลบ';

  @override
  String get tbFieldActions => 'การกระทำของช่อง';

  @override
  String get tbFieldName => 'ชื่อช่อง';

  @override
  String tbFieldNamed(String name) {
    return 'ช่อง: $name';
  }

  @override
  String get tbFieldValue => 'ค่าของช่อง';

  @override
  String get tbFill => 'สีเติม';

  @override
  String get tbFingerDraws => 'นิ้ววาด - แตะเพื่อให้เลื่อนแทน';

  @override
  String get tbFingerScrolls => 'นิ้วเลื่อน (ปากกาวาด) - แตะเพื่อให้วาด';

  @override
  String get tbFlattenAnnotationsTooltip => 'รวมคำอธิบายประกอบเข้ากับหน้า';

  @override
  String get tbFlattenForm => 'รวมแบบฟอร์ม';

  @override
  String get tbFlattenFormBakeValues => 'รวมแบบฟอร์ม - ฝังค่าลงในหน้า';

  @override
  String get tbFlattenLabel => 'รวม';

  @override
  String get tbFont => 'ฟอนต์';

  @override
  String get tbFontSize => 'ขนาดฟอนต์';

  @override
  String get tbFontWidth => 'ความกว้างฟอนต์';

  @override
  String get tbFormFieldsFlattened => 'รวมช่องแบบฟอร์มเข้ากับหน้าแล้ว';

  @override
  String get tbGroupDraw => 'วาด';

  @override
  String get tbGroupEdit => 'แก้ไข';

  @override
  String get tbGroupInsert => 'แทรก';

  @override
  String get tbGroupMarkup => 'มาร์กอัป';

  @override
  String get tbGroupMeasure => 'วัด';

  @override
  String get tbGroupSelect => 'เลือก';

  @override
  String get tbGroupShapes => 'รูปทรง';

  @override
  String get tbImageButtonOption => 'ปุ่มรูปภาพ';

  @override
  String get tbLineEnd => 'ปลายเส้น';

  @override
  String get tbLineSpacing => 'ระยะห่างบรรทัด';

  @override
  String get tbLineStart => 'ต้นเส้น';

  @override
  String get tbLineType => 'ชนิดเส้น';

  @override
  String get tbManageStamps => 'จัดการตราประทับ…';

  @override
  String get tbMarkupHighlight => 'ไฮไลต์';

  @override
  String get tbMarkupHighlightTip => 'ไฮไลต์ส่วนที่เลือก';

  @override
  String get tbMarkupSquiggly => 'เส้นหยักใต้ข้อความ';

  @override
  String get tbMarkupSquigglyTip => 'เส้นหยักใต้ส่วนที่เลือก';

  @override
  String get tbMarkupStrikeOut => 'ขีดฆ่า';

  @override
  String get tbMarkupStrikeOutTip => 'ขีดฆ่าส่วนที่เลือก';

  @override
  String get tbMarkupUnderline => 'ขีดเส้นใต้';

  @override
  String get tbMarkupUnderlineTip => 'ขีดเส้นใต้ส่วนที่เลือก';

  @override
  String get tbMoreColors => 'สีเพิ่มเติม…';

  @override
  String get tbNameArrow => 'ลูกศร';

  @override
  String get tbNameCallout => 'คำบรรยาย';

  @override
  String get tbNameCloudCallout => 'คำบรรยายแบบก้อนเมฆ';

  @override
  String get tbNameCloudPolygon => 'รูปหลายเหลี่ยมแบบก้อนเมฆ';

  @override
  String get tbNameCount => 'นับ';

  @override
  String get tbNameDigitalSignature => 'ลายเซ็นดิจิทัล';

  @override
  String get tbNameDraw => 'วาด';

  @override
  String get tbNameEllipse => 'วงรี';

  @override
  String get tbNameEraser => 'ลบเส้นหมึก';

  @override
  String get tbNameHand => 'มือ';

  @override
  String get tbNameHighlight => 'ไฮไลต์';

  @override
  String get tbNameImage => 'รูปภาพ';

  @override
  String get tbNameLine => 'เส้น';

  @override
  String get tbNameMeasureAngle => 'วัดมุม';

  @override
  String get tbNameMeasureArc => 'วัดความยาวส่วนโค้ง';

  @override
  String get tbNameMeasureCustom => 'การวัดแบบกำหนดเอง (พิมพ์ค่า)';

  @override
  String get tbNameMeasureArea => 'วัดพื้นที่';

  @override
  String get tbNameMeasureDistance => 'วัดระยะทาง';

  @override
  String get tbNameMeasurePerimeter => 'วัดเส้นรอบรูป';

  @override
  String get tbNameMeasureSlope => 'วัดความชัน (สูง/ราบ)';

  @override
  String get tbNameMeasureVolume => 'วัดปริมาตร (พื้นที่ × ความลึก)';

  @override
  String get tbNameNote => 'โน้ต';

  @override
  String get tbNamePolygon => 'รูปหลายเหลี่ยม';

  @override
  String get tbNamePolyline => 'เส้นหลายส่วน';

  @override
  String get tbNameRectangle => 'สี่เหลี่ยมผืนผ้า';

  @override
  String get tbNameSelect => 'เลือก';

  @override
  String get tbNameSignature => 'ลายเซ็น';

  @override
  String get tbNameStamp => 'ตราประทับ';

  @override
  String get tbNameTextBox => 'กล่องข้อความ';

  @override
  String get tbNewFieldType => 'ประเภทช่องใหม่ - ลากบนหน้าเพื่อเพิ่ม';

  @override
  String get tbNoAnnotationsToFlatten => 'ไม่มีคำอธิบายประกอบให้รวม';

  @override
  String get tbNoCustomStamps => 'ไม่มีตราประทับกำหนดเอง';

  @override
  String get tbNoFormFieldsToFlatten => 'ไม่มีช่องแบบฟอร์มให้รวม';

  @override
  String get tbNoRedactionsToApply => 'ไม่มีการปิดบังข้อมูลให้ใช้';

  @override
  String get tbNoteTitle => 'โน้ต';

  @override
  String get tbOpacity => 'ความทึบแสง';

  @override
  String get tbOutline => 'เส้นขอบ';

  @override
  String get tbPatternScale => 'มาตราส่วนลวดลาย';

  @override
  String get tbPickColorFromPage => 'เลือกสีจากหน้า';

  @override
  String get tbRedactAsImages => 'แทนที่หน้าที่ปกปิดด้วยรูปภาพ';

  @override
  String get tbRedactAsImagesDetail =>
      'ปลอดภัยที่สุด: เก็บไว้เฉพาะรูปภาพของแต่ละหน้าที่ปกปิด ข้อความในหน้าเหล่านั้นจะเลือกหรือค้นหาไม่ได้อีก และไฟล์จะมีขนาดใหญ่ขึ้น';

  @override
  String get tbRedactionsApplied => 'ใช้การปิดบังข้อมูลแล้ว';

  @override
  String get tbRedoShortcut => 'ทำซ้ำ (⇧⌘Z)';

  @override
  String get tbReflowFailed =>
      'ไม่สามารถจัดเรียงใหม่ได้ - นี่ไม่ใช่ย่อหน้าคอลัมน์เดียวที่เครื่องมือนี้จัดเรียงใหม่ได้ ลองใช้แทนที่ข้อความแทน';

  @override
  String get tbConvertToFreeText => 'แปลงเป็นกล่องข้อความ';

  @override
  String get tbReflowParagraph => 'จัดเรียงย่อหน้าใหม่';

  @override
  String get tbRenameField => 'เปลี่ยนชื่อช่อง';

  @override
  String get tbRenameFieldEllipsis => 'เปลี่ยนชื่อช่อง…';

  @override
  String get tbReplaceImage => 'แทนที่รูปภาพ';

  @override
  String get tbReplaceImageFailed => 'ไม่สามารถแทนที่รูปภาพได้';

  @override
  String get tbReplaceText => 'แทนที่ข้อความ';

  @override
  String get tbSaveImage => 'บันทึกรูปภาพ';

  @override
  String get tbSaveShortcut => 'บันทึก… (⌘S / Ctrl+S)';

  @override
  String get tbScale => 'มาตราส่วน';

  @override
  String get tbSelectTextForMarkup => 'เลือกข้อความเพื่อใช้มาร์กอัป';

  @override
  String tbSelectionCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'เลือก $count รายการ',
      one: 'การเลือก',
    );
    return '$_temp0';
  }

  @override
  String get tbSetEllipsis => 'ตั้ง…';

  @override
  String get tbStamp => 'ตราประทับ';

  @override
  String get tbStampText => 'ข้อความตราประทับ';

  @override
  String get tbStrokeOpacityFont => 'เส้น ความทึบแสง ฟอนต์';

  @override
  String get tbStrokeWidthLabel => 'ความหนาเส้น';

  @override
  String tbStrokeWidthPreset(String width) {
    return 'เส้น $width';
  }

  @override
  String get tbStyle => 'สไตล์';

  @override
  String get tbTakeoffTotals => 'ยอดรวมการถอดปริมาณ';

  @override
  String get tbTextBorder => 'เส้นขอบข้อความ';

  @override
  String get tbTextColour => 'สีข้อความ';

  @override
  String get tbTextFieldOption => 'ช่องข้อความ';

  @override
  String get tbTextFill => 'สีเติมข้อความ';

  @override
  String get tbTextStyleEllipsis => 'สไตล์ข้อความ…';

  @override
  String get tbTextTitle => 'ข้อความ';

  @override
  String get tbTipCallout => 'คำบรรยาย - ลากจากจุดไปยังตำแหน่งที่กล่องจะไป';

  @override
  String get tbTipCloudCallout =>
      'คำบรรยายแบบก้อนเมฆ - ลากก้อนเมฆรอบพื้นที่ แล้วพิมพ์บันทึก';

  @override
  String get tbTipContent => 'แก้ไขเนื้อหาหน้า';

  @override
  String get tbTipCount => 'นับ - แตะเพื่อวางเครื่องหมายถูกและนับ';

  @override
  String get tbTipDigitalSignature =>
      'ลายเซ็นดิจิทัล - ลากกล่องเพื่อวางและลงนาม';

  @override
  String get tbTipForm =>
      'ช่องแบบฟอร์ม - แตะเพื่อเลือก แตะสองครั้งเพื่อกรอก ลากเพื่อเพิ่ม';

  @override
  String get tbTipHighlightDraw => 'ไฮไลต์ - วาดอิสระ';

  @override
  String get tbTipImage => 'รูปภาพ - แตะเพื่อวาง หรือลากออกเป็นกล่อง';

  @override
  String get tbTipMeasureAngle => 'วัดมุม - คลิกสามจุด';

  @override
  String get tbTipMeasureArc => 'วัดความยาวส่วนโค้ง - คลิกสามจุด';

  @override
  String get tbTipRedact => 'ปิดบังข้อมูล - ลากบริเวณ แล้วใช้งาน';

  @override
  String get tbTipSignature => 'ลายเซ็น - แตะหน้าเพื่อวาง';

  @override
  String get tbTipSnapshot =>
      'สแนปช็อต - ลากบริเวณเพื่อจับภาพ (วางกลับเป็นเวกเตอร์)';

  @override
  String get tbToolContent => 'เนื้อหา';

  @override
  String get tbToolForm => 'แบบฟอร์ม';

  @override
  String get tbToolRedact => 'ปิดบังข้อมูล';

  @override
  String get tbToolSnapshot => 'สแนปช็อต';

  @override
  String get tbTools => 'เครื่องมือ';

  @override
  String get tbTotals => 'ยอดรวม';

  @override
  String get tbTypeTextEachTime => 'พิมพ์ข้อความทุกครั้ง';

  @override
  String get tbUnderline => 'ขีดเส้นใต้';

  @override
  String get tbUndoShortcut => 'เลิกทำ (⌘Z)';

  @override
  String get textStyleFont => 'ฟอนต์';

  @override
  String get textStyleFontSize => 'ขนาดฟอนต์';

  @override
  String get textStyleKeep => 'คงเดิม';

  @override
  String get textStyleStyle => 'สไตล์';

  @override
  String get textStyleText => 'ข้อความ';

  @override
  String get textStyleTextFill => 'สีเติมข้อความ';

  @override
  String get textStyleTitle => 'แก้ไขข้อความและสไตล์';

  @override
  String get thumbAddPage => 'เพิ่มหน้า';

  @override
  String get thumbClearSelection => 'ล้างการเลือก';

  @override
  String thumbCopyPages(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'คัดลอก $count หน้า',
      one: 'คัดลอกหน้า',
    );
    return '$_temp0';
  }

  @override
  String get thumbCopySelectedPages => 'คัดลอกหน้าที่เลือก';

  @override
  String thumbCutPages(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'ตัด $count หน้า',
      one: 'ตัดหน้า',
    );
    return '$_temp0';
  }

  @override
  String get thumbCutSelectedPages => 'ตัดหน้าที่เลือก';

  @override
  String thumbDeletePages(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'ลบ $count หน้า',
      one: 'ลบหน้า',
    );
    return '$_temp0';
  }

  @override
  String get thumbDeleteSelectedPages => 'ลบหน้าที่เลือก';

  @override
  String thumbDuplicatePages(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'ทำสำเนา $count หน้า',
      one: 'ทำสำเนาหน้า',
    );
    return '$_temp0';
  }

  @override
  String get thumbExportPagesEllipsis => 'ส่งออกหน้า…';

  @override
  String thumbExportPagesMenu(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'ส่งออก $count หน้า…',
      one: 'ส่งออกหน้า…',
    );
    return '$_temp0';
  }

  @override
  String get thumbExportSelectedPages => 'ส่งออกหน้าที่เลือก';

  @override
  String get thumbInsertBlankAfter => 'แทรกหน้าว่างหลังจาก';

  @override
  String get thumbInsertBlankBefore => 'แทรกหน้าว่างก่อน';

  @override
  String get thumbInsertFileFailed => 'ไม่สามารถแทรกไฟล์นั้นได้';

  @override
  String get thumbInsertPdf => 'แทรก PDF…';

  @override
  String get thumbPageActions => 'การกระทำของหน้า';

  @override
  String thumbPageNumber(int number) {
    return 'หน้า $number';
  }

  @override
  String get thumbPages => 'หน้า';

  @override
  String thumbPastePages(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'วาง $count หน้า',
      one: 'วางหน้า',
    );
    return '$_temp0';
  }

  @override
  String get thumbRotate180 => 'หมุน 180°';

  @override
  String get thumbRotateLeft => 'หมุนซ้าย';

  @override
  String get thumbRotatePageRight => 'หมุนหน้าไปทางขวา';

  @override
  String get thumbRotateRight => 'หมุนขวา';

  @override
  String get thumbRotateSelectedLeft => 'หมุนหน้าที่เลือกไปทางซ้าย';

  @override
  String get thumbRotateSelectedRight => 'หมุนหน้าที่เลือกไปทางขวา';

  @override
  String thumbSelectedCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'เลือก $count รายการ',
      one: 'เลือก $count รายการ',
    );
    return '$_temp0';
  }

  @override
  String get undo => 'เลิกทำ';

  @override
  String get viewerEditFontUnsafe =>
      'ฟอนต์หรือการเข้ารหัสของ PDF นี้ไม่สามารถแก้ไขได้อย่างปลอดภัย';

  @override
  String get viewerEditNeedsSinglePage => 'การแก้ไขต้องเลือกในหน้าเดียว';

  @override
  String get viewerEditNotEditableRun =>
      'ส่วนที่เลือกนี้ไม่ใช่ข้อความเนื้อหาหน้าที่แก้ไขได้เพียงส่วนเดียว';

  @override
  String get viewerEditStyleUnchangeable =>
      'ฟอนต์ PDF นี้สามารถพิมพ์ใหม่ได้ แต่ไม่สามารถเปลี่ยนสไตล์ได้';

  @override
  String get viewerEditTextStyle => 'แก้ไขข้อความและสไตล์';

  @override
  String get viewerMarkup => 'มาร์กอัป';

  @override
  String get viewerMarkupHighlight => 'ไฮไลต์';

  @override
  String get viewerMarkupSquiggly => 'เส้นหยัก';

  @override
  String get viewerMarkupStrikeOut => 'ขีดฆ่า';

  @override
  String get viewerMarkupUnderline => 'ขีดเส้นใต้';

  @override
  String get viewerSelectAll => 'เลือกทั้งหมด';

  @override
  String get annotationLibraryTitle => 'คลังคำอธิบายประกอบ';

  @override
  String get annotationLibraryEmpty => 'ไม่มีคำอธิบายประกอบที่บันทึกไว้';

  @override
  String get annotationLibraryHelp =>
      'เลือกคำอธิบายประกอบที่รองรับ แล้วเลือก “บันทึกไปยังคลังคำอธิบายประกอบ” จากเมนู ไม่สามารถบันทึกลิงก์และช่องแบบฟอร์มได้';

  @override
  String get annotationLibrarySave => 'บันทึกไปยังคลังคำอธิบายประกอบ';

  @override
  String get annotationLibrarySaveTitle => 'บันทึกคำอธิบายประกอบ';

  @override
  String get annotationLibraryRenameTitle => 'เปลี่ยนชื่อรายการในคลัง';

  @override
  String get annotationLibrarySearchHint => 'ค้นหาในคลัง';

  @override
  String get annotationLibraryNoMatches => 'ไม่พบคำอธิบายประกอบที่ตรงกัน';

  @override
  String get annotationLibraryUngrouped => 'ไม่ได้จัดกลุ่ม';

  @override
  String get annotationLibraryChooseGroup => 'ย้ายไปยังกลุ่ม';

  @override
  String get annotationLibraryNewGroup => 'กลุ่มใหม่…';

  @override
  String get annotationLibraryGroupTitle => 'กลุ่มคำอธิบายประกอบใหม่';

  @override
  String get annotationLibraryRenameGroupTitle =>
      'เปลี่ยนชื่อกลุ่มคำอธิบายประกอบ';

  @override
  String get annotationLibraryRemoveGroup => 'ลบกลุ่ม';

  @override
  String get annotationLibraryPlacementHint =>
      'คลิกหน้าเพื่อวาง กด Escape เพื่อยกเลิก';

  @override
  String get annotationLibraryCustomStamps => 'ตราประทับแบบกำหนดเอง…';

  @override
  String get signatureLibraryManage => 'จัดการลายเซ็น';

  @override
  String get signatureLibraryRenameTitle => 'เปลี่ยนชื่อลายเซ็น';

  @override
  String get signatureLibraryEmpty => 'ไม่มีลายเซ็นที่บันทึกไว้';

  @override
  String get splitTitle => 'แยก PDF…';

  @override
  String get splitHelp =>
      'ป้อนช่วงหน้าโดยคั่นด้วยจุลภาค แต่ละช่วงจะสร้าง PDF แยกกัน';

  @override
  String get splitRanges => 'ช่วงหน้า';

  @override
  String splitInvalidRanges(int count) {
    return 'ใช้หน้า 1–$count โดยคั่นด้วยจุลภาค ช่วงหน้าต้องเรียงจากน้อยไปมาก';
  }

  @override
  String get splitConfirm => 'แยก';

  @override
  String get splitFailed => 'ไม่สามารถแยก PDF นี้ได้';

  @override
  String get guidesSnapHint =>
      'จัดแนวขอบและจุดกึ่งกลางของคำอธิบายประกอบ • กด Alt ค้างไว้เพื่อข้าม';

  @override
  String get tbToolContentDelete => 'ลบ';

  @override
  String get tbTipContentDelete =>
      'ลบเนื้อหา — ลากสี่เหลี่ยม หรือคลิกจุดยอดของรูปหลายเหลี่ยมแล้วดับเบิลคลิกเพื่อเสร็จสิ้น';

  @override
  String get menuConvertToRadioGroup => 'แปลงเป็นกลุ่มปุ่มตัวเลือก';

  @override
  String get menuConvertToComboBox => 'แปลงเป็นกล่องคอมโบ';

  @override
  String get menuConvertToListBox => 'แปลงเป็นกล่องรายการ';

  @override
  String get menuConvertToSignatureField => 'แปลงเป็นช่องลายเซ็น';

  @override
  String get menuEditOptions => 'แก้ไขตัวเลือก…';

  @override
  String get menuAddRadioButton => 'เพิ่มปุ่มในกลุ่ม';

  @override
  String get formOptionsTitle => 'ตัวเลือกของช่อง';

  @override
  String get formOptionsExportValue => 'ค่าส่งออก';

  @override
  String get formOptionsDisplayText => 'ข้อความที่แสดง';

  @override
  String get formOptionsAllowCustomText => 'อนุญาตข้อความที่กำหนดเอง';

  @override
  String get formOptionsMultiSelect => 'อนุญาตให้เลือกหลายรายการ';

  @override
  String get searchFieldHint => 'ค้นหา';

  @override
  String progressiveOpenFailed(String error) {
    return 'ไม่สามารถเปิดเอกสารได้: $error';
  }

  @override
  String get pageRangeExportTitle => 'ส่งออกหน้า';

  @override
  String get pageRangeExportConfirm => 'ส่งออก';

  @override
  String get textStyleKeepFont => 'คงเดิม';

  @override
  String get guidesDialogTitle => 'เส้นนำ การจัดแนว และไม้บรรทัด';

  @override
  String get guidesSmartAlignment => 'เส้นนำการจัดแนวอัจฉริยะ';

  @override
  String get guidesPageRulers => 'ไม้บรรทัดหน้า';

  @override
  String get guidesPageRulersHint => 'แสดงการวัดเป็นพอยต์ที่ขอบหน้า';

  @override
  String get guidesVerticalCursorLine => 'เส้นเคอร์เซอร์แนวตั้ง';

  @override
  String get guidesHorizontalCursorLine => 'เส้นเคอร์เซอร์แนวนอน';

  @override
  String get guidesSnapToGrid => 'จัดแนวกับเส้นตาราง';

  @override
  String get guidesSnapToGridHint => 'กด Alt ค้างไว้เพื่อข้ามการจัดแนว';

  @override
  String get guidesShowGrid => 'แสดงเส้นตาราง';

  @override
  String get guidesShowGridHint => 'แสดงผลเท่านั้น ไม่ได้เพิ่มลงใน PDF';

  @override
  String get guidesGridSpacing => 'ระยะห่างเส้นตาราง';

  @override
  String guidesGridSpacingValue(String value) {
    return '$value pt';
  }

  @override
  String get shellCursorGuidesAndGrid => 'เส้นนำเคอร์เซอร์และเส้นตาราง';

  @override
  String get commandSaveAs => 'บันทึกเป็น…';

  @override
  String get dialogDismiss => 'ปิด';

  @override
  String get insertPagesTitle => 'แทรกหน้า';

  @override
  String get insertPagesFiles => 'ไฟล์';

  @override
  String get insertPagesAddFiles => 'เพิ่มไฟล์…';

  @override
  String get insertPagesSortByName => 'เรียงตามชื่อ';

  @override
  String get insertPagesNoFiles => 'เพิ่ม PDF อย่างน้อยหนึ่งไฟล์เพื่อแทรก';

  @override
  String insertPagesOpenFailed(String names) {
    return 'เปิด $names ไม่ได้ ไฟล์อาจเสียหายหรือมีการป้องกันด้วยรหัสผ่าน';
  }

  @override
  String insertPagesFilePageCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count หน้า',
    );
    return '$_temp0';
  }

  @override
  String get insertPagesMoveUp => 'ย้ายขึ้น';

  @override
  String get insertPagesMoveDown => 'ย้ายลง';

  @override
  String get insertPagesRemoveFile => 'นำออกจากรายการ';

  @override
  String get insertPagesRange => 'หน้า';

  @override
  String get insertPagesRangeHint => 'ทั้งหมด (เช่น 1-3, 7)';

  @override
  String insertPagesRangeInvalid(int count) {
    return 'ใช้หน้า 1–$count เช่น 1-3, 7';
  }

  @override
  String get insertPagesSubsetAll => 'ทุกหน้า';

  @override
  String get insertPagesSubsetOdd => 'หน้าคี่';

  @override
  String get insertPagesSubsetEven => 'หน้าคู่';

  @override
  String get insertPagesReverse => 'ลำดับย้อนกลับ';

  @override
  String get insertPagesPlacement => 'ตำแหน่ง';

  @override
  String get insertPagesBefore => 'ก่อน';

  @override
  String get insertPagesAfter => 'หลัง';

  @override
  String get insertPagesFirstPage => 'หน้าแรก';

  @override
  String get insertPagesLastPage => 'หน้าสุดท้าย';

  @override
  String get insertPagesPage => 'หน้า';

  @override
  String get insertPagesPageNumber => 'เลขหน้า';

  @override
  String insertPagesOfCount(int count) {
    return '/ $count';
  }

  @override
  String insertPagesPageInvalid(int count) {
    return 'ป้อน 1–$count';
  }

  @override
  String get insertPagesInterleave => 'แทรกสลับหน้า';

  @override
  String get insertPagesInterleaveHelp =>
      'สลับหน้าที่แทรกกับหน้าเดิมตั้งแต่ตำแหน่งที่เลือก เช่น เพื่อรวมหน้าคี่และหน้าคู่ที่สแกนแยกกัน';

  @override
  String get insertPagesRunInserted => 'จำนวนหน้าที่แทรกแต่ละครั้ง';

  @override
  String get insertPagesRunExisting => 'จำนวนหน้าเอกสารที่คั่น';

  @override
  String get insertPagesIncludeBookmarks => 'รวมบุ๊กมาร์ก';

  @override
  String get insertPagesBookmarkFiles => 'เพิ่มบุ๊กมาร์กสำหรับแต่ละไฟล์';

  @override
  String insertPagesSummary(int inserted, int total) {
    return 'จะแทรก $inserted หน้า เอกสารจะมีทั้งหมด $total หน้า';
  }

  @override
  String get insertPagesConfirm => 'แทรก';

  @override
  String get shellBakePageColor => 'บันทึกสีหน้าลงในไฟล์';

  @override
  String get pageColorNotBakedSigned =>
      'ไม่ได้บันทึกสีหน้าลงในไฟล์: การเปลี่ยนหน้าจะทำให้ลายเซ็นไม่ถูกต้อง';

  @override
  String get table => 'ตาราง';

  @override
  String get tableEdit => 'แก้ไขตาราง';

  @override
  String get tableRows => 'แถว';

  @override
  String get tableColumns => 'คอลัมน์';

  @override
  String get tableStyle => 'รูปแบบตาราง';

  @override
  String get tableStyleHint => 'ใช้กับทั้งตาราง';

  @override
  String get tableBackgroundColor => 'สีพื้นหลัง';

  @override
  String get tableHeaderColor => 'สีหัวตาราง';

  @override
  String get tableTextColor => 'สีตัวอักษร';

  @override
  String get tableGridLines => 'เส้นตาราง';

  @override
  String get tableGridColor => 'สีเส้นตาราง';

  @override
  String get tableGridWidth => 'ความหนาเส้นตาราง';

  @override
  String get tableHeaderRow => 'แถวส่วนหัว';

  @override
  String get tableColumnWidth => 'ความกว้างคอลัมน์';

  @override
  String get tableRowHeight => 'ความสูงแถว';

  @override
  String get tableSelectionHint =>
      'คลิกเซลล์เพื่อแก้ไข กด Shift พร้อมคลิกเพื่อเลือกช่วง คัดลอกและวางเพื่อแลกเปลี่ยนค่าเซลล์กับ Excel';

  @override
  String get tableClipboardError =>
      'ตารางในคลิปบอร์ดไม่ถูกต้อง หรือเกิน 500 แถว 100 คอลัมน์ หรือ 20,000 เซลล์';

  @override
  String get duplicate => 'ทำสำเนา';

  @override
  String thumbResizePages(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'ปรับขนาด $count หน้า…',
      one: 'ปรับขนาดหน้า…',
    );
    return '$_temp0';
  }

  @override
  String thumbFlattenPages(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'รวม $count หน้า',
      one: 'รวมหน้า',
    );
    return '$_temp0';
  }

  @override
  String pageResizeTitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'ปรับขนาด $count หน้า',
      one: 'ปรับขนาดหน้า',
    );
    return '$_temp0';
  }

  @override
  String get pageResizeSize => 'ขนาดหน้า';

  @override
  String get pageResizeCustom => 'กำหนดเอง';

  @override
  String get pageResizePortrait => 'แนวตั้ง';

  @override
  String get pageResizeLandscape => 'แนวนอน';

  @override
  String get pageResizeWidth => 'ความกว้าง';

  @override
  String get pageResizeHeight => 'ความสูง';

  @override
  String get pageResizeScaleToFit => 'ปรับขนาดเนื้อหาให้พอดี';

  @override
  String get pageCropToContent => 'ครอบตัดให้พอดีกับเนื้อหา…';

  @override
  String get pageCropScanning => 'กำลังตรวจสอบหน้า…';

  @override
  String get pageCropNothing => 'ไม่พบขอบว่างที่สามารถครอบตัดได้อย่างปลอดภัย';

  @override
  String get pageCropExplanation =>
      'การครอบตัดจะซ่อนขอบว่างโดยไม่เปลี่ยนมาตราส่วนหรือลบเนื้อหา';

  @override
  String get pageResizeKeepSize => 'คงขนาดเนื้อหาไว้';

  @override
  String get pageResizeConfirm => 'ปรับขนาด';

  @override
  String get pageResizeInvalid =>
      'ป้อนความกว้างและความสูงระหว่าง 0 ถึง 200 นิ้ว';

  @override
  String get thumbArrangePages => 'จัดเรียงหน้าใหม่…';

  @override
  String get pageArrangeTitle => 'จัดเรียงหน้าใหม่';

  @override
  String pageArrangeSelected(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count หน้าที่เลือก',
    );
    return '$_temp0';
  }

  @override
  String get pageArrangeAll => 'ทุกหน้า';

  @override
  String get pageArrangeReverse => 'กลับลำดับ';

  @override
  String get pageArrangeReverseHint => 'หน้าสุดท้ายขึ้นก่อน';

  @override
  String get pageArrangeInterleave => 'สลับครึ่งแรกกับครึ่งหลัง';

  @override
  String get pageArrangeInterleaveHint => 'สลับครึ่งแรกกับครึ่งหลังทีละหน้า';

  @override
  String get pageArrangeInterleaveReversed => 'สลับ โดยกลับลำดับครึ่งหลัง';

  @override
  String get pageArrangeInterleaveReversedHint =>
      'รวมงานสแกนสองหน้าที่ด้านหลังออกมาจากหน้าสุดท้ายก่อน';

  @override
  String get pageArrangeSeparate => 'แยกหน้าคี่และหน้าคู่';

  @override
  String get pageArrangeSeparateHint =>
      'ตำแหน่งคี่ก่อน แล้วตามด้วยคู่ ใช้ย้อนการสลับ';

  @override
  String pageArrangePreview(String pages) {
    return 'ลำดับใหม่: $pages';
  }

  @override
  String get pageArrangeUnchanged => 'ไม่มีอะไรเปลี่ยนสำหรับหน้าเหล่านี้';

  @override
  String get pageArrangeConfirm => 'จัดเรียงใหม่';

  @override
  String get tbBarGrip => 'ลากเพื่อเชื่อมต่อ หรือคลิกเพื่อเลือกตำแหน่ง';

  @override
  String get tbDockTop => 'บน';

  @override
  String get tbDockBottom => 'ล่าง';

  @override
  String get tbDockLeft => 'ซ้าย';

  @override
  String get tbDockRight => 'ขวา';

  @override
  String get tbDockWithMainToolbar => 'รวมกับแถบเครื่องมือหลัก';

  @override
  String get tbStyleInToolBars => 'ภายในแถบเครื่องมือ';

  @override
  String get tbSeparateStyleBar => 'แถบสไตล์แยก';

  @override
  String get tbToolbarLayout => 'เค้าโครงแถบเครื่องมือ';

  @override
  String get tbToolbarLayoutMain => 'แถบเครื่องมือหลัก';

  @override
  String get tbToolbarLayoutStyle => 'ตัวควบคุมสไตล์';

  @override
  String get tbToolbarLayoutStyleHint =>
      'แถบสไตล์รวมสี เส้น ความทึบ และแบบอักษรไว้ที่เดียวสำหรับทุกเครื่องมือและทุกการเลือก';

  @override
  String get tbToolbarLayoutToolBars => 'แถบเครื่องมือ';

  @override
  String get tbToolbarLayoutToolBarsHint =>
      'แถบเครื่องมือที่เชื่อมไว้ที่ขอบจะเปิดค้างอยู่ตรงนั้น หากรวมกับแถบหลัก จะเปิดเมื่อคุณเลือกกลุ่มของมัน';

  @override
  String get tbToolbarLayoutReset => 'รีเซ็ตเค้าโครง';

  @override
  String get tbToolbarMode => 'แถบเครื่องมือ';

  @override
  String get tbToolbarDocked => 'เชื่อมไว้ที่ขอบ';

  @override
  String get tbToolbarFloating => 'ลอยอยู่เหนือหน้า';

  @override
  String get tbFloatingToolbar => 'ลอยเหนือหน้า';

  @override
  String get tbPropertiesHint =>
      'เลือกเครื่องมือหรือเลือกมาร์กอัปเพื่อดูคุณสมบัติ';

  @override
  String get tbToolbarLayoutPropertiesHint =>
      'แถบคุณสมบัติแสดงการทำงานของสิ่งที่เลือก รวมถึงตัวเลือกและสไตล์ของเครื่องมือไว้ที่เดียว';

  @override
  String get tbFloatingToolbars => 'แถบเครื่องมือแบบลอย';

  @override
  String get tbFloatingToolbarsHint =>
      'แสดงแถบเครื่องมือลอยเหนือหน้าแทนการเชื่อมไว้ที่ขอบหน้าต่าง';

  @override
  String get tbPackToolbars => 'จัดแถบเครื่องมือให้ชิดกัน';

  @override
  String get tbPackToolbarsHint =>
      'เติมช่องว่างในแถวก่อนหน้าเพื่อให้แถบเครื่องมือที่ยึดไว้ใช้พื้นที่น้อยลง แถบเครื่องมืออาจไม่เรียงตามลำดับ';

  @override
  String get tbMainInHeader => 'แถบเครื่องมือหลักในส่วนหัว';

  @override
  String get tbMainInHeaderHint =>
      'แสดงเลิกทำ ทำซ้ำ มือ และเลือก ข้างช่องค้นหาเมื่อแถบเครื่องมือยึดไว้ด้านบน';

  @override
  String get tbShowToolbarNames => 'แสดงชื่อแถบเครื่องมือ';

  @override
  String get tbShowToolbarNamesHint =>
      'ติดป้ายชื่อแถบเครื่องมือที่ยึดไว้แต่ละแถบ (มาร์กอัป วาด…) ข้างเครื่องมือ ปิดไว้จะประหยัดพื้นที่ ชื่อยังอยู่ในคำแนะนำเครื่องมือ';

  @override
  String get tbCustomizeToolbars => 'ปรับแต่งแถบเครื่องมือ';

  @override
  String get tbCustomizeToolbarsHint =>
      'แสดงที่จับเพื่อลากแถบเครื่องมือไปยังขอบอื่นหรือจัดลำดับใหม่ คลิกเสร็จสิ้นเมื่อทำเสร็จ';

  @override
  String get tbMoveEarlier => 'ย้ายไปก่อน';

  @override
  String get tbMoveLater => 'ย้ายไปหลัง';
}
