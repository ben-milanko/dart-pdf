// ignore_for_file: deprecated_member_use

// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'dart_pdf_editor_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Ukrainian (`uk`).
class DartPdfEditorLocalizationsUk extends DartPdfEditorLocalizations {
  DartPdfEditorLocalizationsUk([String locale = 'uk']) : super(locale);

  @override
  String get textVerticalAlign => 'Вертикальне вирівнювання';

  @override
  String get textAlignTop => 'Вирівняти текст за верхнім краєм';

  @override
  String get textAlignMiddle => 'Вирівняти текст по центру';

  @override
  String get textAlignBottom => 'Вирівняти текст за нижнім краєм';

  @override
  String get add => 'Додати';

  @override
  String get annotCaret => 'Каретка';

  @override
  String get annotCircle => 'Коло';

  @override
  String get annotFileAttachment => 'Вкладений файл';

  @override
  String get annotFreeText => 'Текстове поле';

  @override
  String get annotHighlight => 'Виділення';

  @override
  String get annotInk => 'Малюнок';

  @override
  String get annotLine => 'Лінія';

  @override
  String get annotLink => 'Посилання';

  @override
  String get annotPolygon => 'Багатокутник';

  @override
  String get annotPolyline => 'Ламана лінія';

  @override
  String get annotRedact => 'Приховування';

  @override
  String get annotSquare => 'Квадрат';

  @override
  String get annotSquiggly => 'Хвиляста лінія';

  @override
  String get annotStamp => 'Штамп';

  @override
  String get annotStrikeOut => 'Закреслення';

  @override
  String get annotText => 'Нотатка';

  @override
  String get notePopupKeepOpen => 'Залишити відкритою';

  @override
  String get annotUnderline => 'Підкреслення';

  @override
  String get annotWidget => 'Поле форми';

  @override
  String get apply => 'Застосувати';

  @override
  String get bookmarkAdd => 'Додати закладку';

  @override
  String get bookmarkAddChild => 'Додати дочірню закладку';

  @override
  String get bookmarkCollapse => 'Згорнути';

  @override
  String get bookmarkDelete => 'Видалити закладку';

  @override
  String get bookmarkEdit => 'Редагувати закладку';

  @override
  String get bookmarkEmpty => 'Немає закладок';

  @override
  String get bookmarkExpand => 'Розгорнути';

  @override
  String get bookmarkExpandedByDefault => 'Розгорнуто за замовчуванням';

  @override
  String get bookmarkNoDestination => 'Немає призначення';

  @override
  String get bookmarkPageFieldLabel => 'Сторінка';

  @override
  String bookmarkPageLabel(int number) {
    return 'Сторінка $number';
  }

  @override
  String bookmarkPageRangeHint(int count) {
    return '1-$count';
  }

  @override
  String get bookmarkTitle => 'Закладки';

  @override
  String get bookmarkTitleLabel => 'Заголовок';

  @override
  String get bookmarkUntitled => 'Без назви';

  @override
  String get cancel => 'Скасувати';

  @override
  String get clear => 'Очистити';

  @override
  String get close => 'Закрити';

  @override
  String get colorApplyingChanges => 'Застосування змін кольору…';

  @override
  String get colorColorFormat => 'Формат кольору';

  @override
  String get colorColorTitle => 'Колір';

  @override
  String colorColorsSelected(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Вибрано $count кольору',
      many: 'Вибрано $count кольорів',
      few: 'Вибрано $count кольори',
      one: 'Вибрано $count колір',
    );
    return '$_temp0';
  }

  @override
  String get colorDocumentColors => 'Кольори документа';

  @override
  String get colorFillColors => 'Кольори заливки';

  @override
  String get colorFind => 'Знайти';

  @override
  String get colorInDocument => 'У документі';

  @override
  String get colorNoColorsFound => 'Кольорів поки що не знайдено';

  @override
  String get colorNoPageContentColors => 'Кольорів вмісту сторінки не знайдено';

  @override
  String get colorPalette => 'Палітра';

  @override
  String get colorPickColor => 'Вибрати колір';

  @override
  String get colorProcessingTitle => 'Обробка кольорів';

  @override
  String get colorRecent => 'Нещодавні';

  @override
  String get colorReplace => 'Замінити';

  @override
  String get colorReplaceWithTransparent => 'Замінити прозорістю';

  @override
  String get colorScanning => 'Сканування…';

  @override
  String colorScanningProgress(int progress, int total) {
    return 'Сканування $progress / $total';
  }

  @override
  String colorSelectedPages(int count) {
    return 'Вибрані сторінки ($count)';
  }

  @override
  String get colorStrokeColors => 'Кольори обведення';

  @override
  String get colorTolerance => 'Допуск';

  @override
  String get colorTransparent => 'Прозорий';

  @override
  String get colorWholeDocument => 'Весь документ';

  @override
  String get compareAdded => 'Додано';

  @override
  String get compareAfter => 'Після';

  @override
  String get compareAlignAllPages => 'Застосувати до всіх сторінок';

  @override
  String get compareAlignAutomatic => 'Автоматично';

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

    return 'Розмір $scaleString%, зсув $distanceString мм';
  }

  @override
  String get compareAllHidden => 'Усі зміни приховано';

  @override
  String get compareBefore => 'До';

  @override
  String compareChangeCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count зміни',
      many: '$count змін',
      few: '$count зміни',
      one: '1 зміна',
    );
    return '$_temp0';
  }

  @override
  String get compareChanged => 'Змінено';

  @override
  String get compareChangeList => 'Список змін';

  @override
  String compareChangePosition(int current, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count зміни',
      many: '$count змін',
      few: '$count зміни',
      one: '1 зміна',
    );
    return '$current / $_temp0';
  }

  @override
  String get compareComparing => 'Порівняння…';

  @override
  String get compareEmptyLabel => '(порожньо)';

  @override
  String compareFailedPage(int page) {
    return 'Не вдалося порівняти сторінку $page';
  }

  @override
  String get compareLineUp => 'Сумістити аркуші';

  @override
  String get compareMoveLeft => 'Зсунути ліворуч';

  @override
  String get compareMoveRight => 'Зсунути праворуч';

  @override
  String get compareNextChange => 'Наступна зміна';

  @override
  String get compareNoChanges => 'Немає змін';

  @override
  String get compareNoDifferences => 'Немає відмінностей між двома документами';

  @override
  String get compareOverlay => 'Накладання';

  @override
  String comparePageAdded(int page) {
    return 'Сторінку $page додано';
  }

  @override
  String comparePageHeader(int page) {
    return 'Сторінка $page';
  }

  @override
  String comparePageOnlyBefore(int page) {
    return 'Сторінка $page є лише в документі «До»';
  }

  @override
  String comparePageRemoved(int page) {
    return 'Сторінку $page вилучено';
  }

  @override
  String comparePickNew(int number) {
    return 'Точка $number з 2: торкніться того самого кута в «Після»';
  }

  @override
  String comparePickOld(int number) {
    return 'Точка $number з 2: торкніться чіткого кута в «До»';
  }

  @override
  String get comparePickPoints => 'Вказати дві точки';

  @override
  String get comparePointsDoNotFit =>
      'За цими точками аркуші не суміщаються. Виберіть на обох аркушах ті самі два місця, віддалені одне від одного.';

  @override
  String get comparePreviousChange => 'Попередня зміна';

  @override
  String get compareRemoved => 'Вилучено';

  @override
  String get compareSideBySide => 'Поруч';

  @override
  String get compareSwap => 'Поміняти місцями «до» і «після»';

  @override
  String get compareUnchanged => 'Без змін';

  @override
  String get copy => 'Копіювати';

  @override
  String get cut => 'Вирізати';

  @override
  String get delete => 'Видалити';

  @override
  String get done => 'Готово';

  @override
  String get edit => 'Редагувати';

  @override
  String get editorViewAuthorNameTitle => 'Ім’я автора';

  @override
  String get lineStyleDashDot => 'Штрих-пунктир';

  @override
  String get lineStyleDashed => 'Штрихова';

  @override
  String get lineStyleDotted => 'Пунктирна';

  @override
  String get lineStyleSolid => 'Суцільна';

  @override
  String get measCalibrate => 'Калібрувати';

  @override
  String get measCalibrateScale => 'Калібрувати масштаб';

  @override
  String get measDepthLabel => 'Глибина: ';

  @override
  String get measKindAngle => 'Кут';

  @override
  String get measKindArc => 'Дуга';

  @override
  String get measKindArea => 'Площа';

  @override
  String get measKindCount => 'Кількість';

  @override
  String get measKindLength => 'Довжина';

  @override
  String get measKindNetArea => 'Чиста площа';

  @override
  String get measKindPerimeter => 'Периметр';

  @override
  String get measKindSlope => 'Ухил';

  @override
  String get measKindVolume => 'Об’єм';

  @override
  String get measLineRepresents => 'Намальована вами лінія відповідає:';

  @override
  String get measMeasure => 'Виміряти';

  @override
  String get measThisPage => 'Ця сторінка';

  @override
  String get measAllUnscaled => 'Усі сторінки без масштабу';

  @override
  String get measSetScale => 'Установити масштаб вимірювання';

  @override
  String get measSetScaleButton => 'Установити масштаб';

  @override
  String get measVolumeDepth => 'Глибина об’єму';

  @override
  String get measCustomValueTitle => 'Значення вимірювання';

  @override
  String get menuAddNode => 'Додати вузол';

  @override
  String get menuEditMeasurementValue => 'Змінити значення вимірювання';

  @override
  String get menuAddLeader => 'Додати лінію виноски';

  @override
  String menuApplyAnnotationsToPagesTitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Застосувати анотації до сторінок',
      one: 'Застосувати анотацію до сторінок',
    );
    return '$_temp0';
  }

  @override
  String get menuApplyToPages => 'Застосувати до сторінок…';

  @override
  String get propLeader => 'Виноска';

  @override
  String get propOutlineWidth => 'Товщина контуру';

  @override
  String get menuRotateSelection => 'Повернути навколо центру виділення…';

  @override
  String get menuRotateEach => 'Повернути кожну анотацію…';

  @override
  String get rotationAngleTitle =>
      'Обертання (градуси, проти годинникової стрілки)';

  @override
  String get menuGroup => 'Згрупувати';

  @override
  String get menuUngroup => 'Розгрупувати';

  @override
  String get menuBringToFront => 'На передній план';

  @override
  String get menuCheck => 'Позначити';

  @override
  String get menuChooseValue => 'Вибрати значення…';

  @override
  String get menuClearCheck => 'Зняти позначку';

  @override
  String get menuConvertToCheckBox => 'Перетворити на прапорець';

  @override
  String get menuConvertToImageButton => 'Перетворити на кнопку із зображенням';

  @override
  String get menuConvertToTextField => 'Перетворити на текстове поле';

  @override
  String get menuDeleteField => 'Видалити поле';

  @override
  String get menuEditValue => 'Редагувати значення…';

  @override
  String get menuFieldName => 'Назва поля';

  @override
  String get menuFieldValue => 'Значення поля';

  @override
  String get menuFlattenForm => 'Звести форму';

  @override
  String get menuLock => 'Заблокувати';

  @override
  String get menuUnlock => 'Розблокувати';

  @override
  String get menuRecolour => 'Перефарбувати…';

  @override
  String get menuSaveAsImage => 'Зберегти як зображення…';

  @override
  String get menuRemoveNode => 'Вилучити вузол';

  @override
  String get menuRemoveLeader => 'Вилучити лінію виноски';

  @override
  String get menuAddNoteHere => 'Додати нотатку тут';

  @override
  String get menuEditLink => 'Редагувати посилання…';

  @override
  String get menuRemoveLink => 'Видалити посилання';

  @override
  String get linkEditDialogTitle => 'Редагувати посилання';

  @override
  String get menuSaveToStamps => 'Зберегти у штампи';

  @override
  String get menuSetAsDefaultStyle => 'Установити як стиль за замовчуванням';

  @override
  String get menuRename => 'Перейменувати…';

  @override
  String get menuSelectOption => 'Вибрати варіант';

  @override
  String get menuSendToBack => 'На задній план';

  @override
  String get menuSetImage => 'Установити зображення…';

  @override
  String get menuTextStyle => 'Стиль тексту…';

  @override
  String get none => 'Немає';

  @override
  String get ok => 'OK';

  @override
  String get overlayColor => 'Колір';

  @override
  String get overlayEditText => 'Редагувати текст';

  @override
  String get overlayFont => 'Шрифт';

  @override
  String get overlayLarger => 'Більше';

  @override
  String get overlayMore => 'Більше';

  @override
  String get overlayNote => 'Нотатка';

  @override
  String get overlaySmaller => 'Менше';

  @override
  String get overlayStampText => 'Текст штампа';

  @override
  String get linkDialogTitle => 'Додати посилання';

  @override
  String get linkKindWeb => 'Веб-адреса';

  @override
  String get linkKindPage => 'Сторінка в документі';

  @override
  String get linkUrlLabel => 'URL';

  @override
  String get linkPageLabel => 'Номер сторінки';

  @override
  String get toolLink => 'Посилання';

  @override
  String get overlayUnderline => 'Підкреслення';

  @override
  String pageRangeErrorBounds(int count) {
    return 'Уведіть сторінки в діапазоні від 1 до $count.';
  }

  @override
  String get pageRangeErrorOrder =>
      'Остання сторінка не повинна бути раніше за першу.';

  @override
  String get pageRangeFrom => 'Від';

  @override
  String pageRangePageCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count сторінки',
      many: '$count сторінок',
      few: '$count сторінки',
      one: '1 сторінка',
    );
    return '$_temp0';
  }

  @override
  String get pageRangeTo => 'До';

  @override
  String get panelDragToMovePanel => 'Перетягніть, щоб перемістити панель';

  @override
  String get paste => 'Вставити';

  @override
  String get propAlign => 'Вирівнювання';

  @override
  String get propAlignCenter => 'Вирівняти по центру';

  @override
  String get propAlignLeft => 'Вирівняти ліворуч';

  @override
  String get propAlignRight => 'Вирівняти праворуч';

  @override
  String propAnnotationCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count анотації',
      many: '$count анотацій',
      few: '$count анотації',
      one: '$count анотація',
    );
    return '$_temp0';
  }

  @override
  String get propAuthor => 'Автор';

  @override
  String get propAutoSize => 'Автопідбір розміру';

  @override
  String get propBold => 'Жирний';

  @override
  String get propBoldLetter => 'B';

  @override
  String get propBundledFont => 'Вбудований шрифт';

  @override
  String get propCallout => 'Виноска';

  @override
  String get propCharSpacing => 'Міжсимвольний інтервал';

  @override
  String get propColor => 'Колір';

  @override
  String get propColour => 'Колір';

  @override
  String get propContents => 'Вміст';

  @override
  String get propCornerRadius => 'Радіус кута';

  @override
  String get propEditsApplyToAll =>
      'Зміни застосовуються до всіх сумісних анотацій';

  @override
  String get propFieldName => 'Назва поля';

  @override
  String get propFieldTypeCheckBox => 'Прапорець';

  @override
  String get propFieldTypeComboBox => 'Поле зі списком';

  @override
  String get propFieldTypeImageButton => 'Кнопка із зображенням';

  @override
  String get propFieldTypeListBox => 'Список';

  @override
  String get propFieldTypeRadioGroup => 'Група перемикачів';

  @override
  String get propFieldTypeSignature => 'Підпис';

  @override
  String get propFieldTypeText => 'Текстове поле';

  @override
  String propFieldTypeTooltip(String type) {
    return 'Тип поля: $type';
  }

  @override
  String get propFieldTypeUnknown => 'Невідоме поле';

  @override
  String get propFill => 'Заливка';

  @override
  String get propFont => 'Шрифт';

  @override
  String get propFontSubsetTooltip =>
      'Цей шрифт є підмножиною — можна вводити лише символи, уже використані в документі.';

  @override
  String get propFontWidth => 'Ширина шрифту';

  @override
  String get propGeometryHeight => 'В';

  @override
  String get propGeometryWidth => 'Ш';

  @override
  String get propGeometryX => 'X';

  @override
  String get propGeometryY => 'Y';

  @override
  String get propItalic => 'Курсив';

  @override
  String get propItalicLetter => 'I';

  @override
  String get propLimitedCharacters => 'Обмежені символи';

  @override
  String get propLineEnd => 'Кінець лінії';

  @override
  String get propLineEndingButt => 'Плоский';

  @override
  String get propLineEndingCircle => 'Коло';

  @override
  String get propLineEndingClosedArrow => 'Закрита стрілка';

  @override
  String get propLineEndingClosedArrowRev => 'Закрита стрілка (зворотна)';

  @override
  String get propLineEndingDiamond => 'Ромб';

  @override
  String get propLineEndingOpenArrow => 'Відкрита стрілка';

  @override
  String get propLineEndingOpenArrowRev => 'Відкрита стрілка (зворотна)';

  @override
  String get propLineEndingSlash => 'Скіс';

  @override
  String get propLineEndingSquare => 'Квадрат';

  @override
  String get propLineSpacing => 'Міжрядковий інтервал';

  @override
  String get propLineStart => 'Початок лінії';

  @override
  String get propLineType => 'Тип лінії';

  @override
  String get propRegion => 'Позначена область';

  @override
  String get propRegionPolygon => 'Багатокутник';

  @override
  String get propRegionCloud => 'Хмара';

  @override
  String get propLoadFont => 'Завантажити шрифт…';

  @override
  String get propLoadFontSubtitle => 'Файл TTF або OTF';

  @override
  String get propMoreColors => 'Більше кольорів…';

  @override
  String get propMultiline => 'Багаторядкове';

  @override
  String get propNoFill => 'Без заливки';

  @override
  String get propNoFontsFound => 'Шрифтів не знайдено';

  @override
  String get propNoOutline => 'Без контуру';

  @override
  String get propOpacity => 'Непрозорість';

  @override
  String get propOutline => 'Контур';

  @override
  String get propPageLabel => 'Сторінка';

  @override
  String propPageNumber(int number) {
    return 'Сторінка $number';
  }

  @override
  String get propPropertiesTitle => 'Властивості';

  @override
  String get propRecentlyUsed => 'Нещодавно використані';

  @override
  String get propScale => 'Масштаб';

  @override
  String get propSearchFonts => 'Пошук шрифтів';

  @override
  String get propSectionAllFonts => 'Усі шрифти';

  @override
  String get propSectionAppearance => 'Вигляд';

  @override
  String get propSectionContent => 'Вміст';

  @override
  String get propSectionComments => 'Коментарі';

  @override
  String get propSectionFormField => 'Поле форми';

  @override
  String get propSectionInThisDocument => 'У цьому документі';

  @override
  String get propSectionPositionSize => 'Позиція та розмір (pt)';

  @override
  String get propSectionSelection => 'Виділення';

  @override
  String get propSectionText => 'Текст';

  @override
  String get propSelectAnnotationPrompt =>
      'Виберіть анотацію, щоб побачити її властивості';

  @override
  String get propSize => 'Розмір';

  @override
  String get propStandardPdfFont => 'Стандартний шрифт PDF';

  @override
  String get propStroke => 'Обведення';

  @override
  String get propStyle => 'Стиль';

  @override
  String get propSystemFont => 'Системний шрифт';

  @override
  String get propType => 'Тип';

  @override
  String get propUnderline => 'Підкреслення';

  @override
  String get propVaries => 'Різняться';

  @override
  String get redo => 'Повторити';

  @override
  String get reflowNoContent => 'Немає видобувного вмісту';

  @override
  String reflowPageLabel(int number) {
    return 'Сторінка $number';
  }

  @override
  String get reflowSaveOrShare => 'Зберегти або поділитися';

  @override
  String get reflowViewFigure => 'Переглянути зображення';

  @override
  String get remove => 'Вилучити';

  @override
  String get rename => 'Перейменувати';

  @override
  String get reset => 'Скинути';

  @override
  String get save => 'Зберегти';

  @override
  String get sbarActionJavaScript => 'JavaScript';

  @override
  String sbarActionPage(int page) {
    return 'Сторінка $page';
  }

  @override
  String get sbarCallout => 'Виноска';

  @override
  String get sbarFieldButton => 'Поле-кнопка';

  @override
  String get sbarFieldChoice => 'Поле вибору';

  @override
  String get sbarFieldGeneric => 'Поле форми';

  @override
  String get sbarFieldSignature => 'Поле підпису';

  @override
  String get sbarFieldText => 'Текстове поле';

  @override
  String get sbarStateAccepted => 'Прийнято';

  @override
  String get sbarStateCancelled => 'Скасовано';

  @override
  String get sbarStateMarked => 'Позначено';

  @override
  String get sbarStateRejected => 'Відхилено';

  @override
  String get sbarStateResolved => 'Вирішено';

  @override
  String get sbarStateUnmarked => 'Знято позначку';

  @override
  String get searchAnnotations => 'Пошук в анотаціях';

  @override
  String get searchClearSearch => 'Очистити пошук';

  @override
  String get searchEmptyHint =>
      'Виконайте пошук у документі, щоб побачити тут усі збіги';

  @override
  String get searchMatchCase => 'Враховувати регістр';

  @override
  String searchMatchCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count збігу',
      many: '$count збігів',
      few: '$count збіги',
      one: '1 збіг',
    );
    return '$_temp0';
  }

  @override
  String get searchNextMatch => 'Наступний збіг';

  @override
  String searchNoMatches(String query) {
    return 'Немає збігів для «$query»';
  }

  @override
  String searchPageHeader(int page) {
    return 'Сторінка $page';
  }

  @override
  String get searchPreviousMatch => 'Попередній збіг';

  @override
  String get searchRegex => 'Регулярний вираз';

  @override
  String get searchReplace => 'Замінити';

  @override
  String get searchReplaceAll => 'Замінити все';

  @override
  String get searchReplaceHint => 'Замінити на';

  @override
  String get searchReplaceNotTargetable =>
      'Цей збіг не можна замінити окремо — скористайтеся «Замінити все» або відредагуйте його інструментом вмісту';

  @override
  String searchReplaced(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Замінено $count збігу',
      many: 'Замінено $count збігів',
      few: 'Замінено $count збіги',
      one: 'Замінено 1 збіг',
      zero: 'Нічого не замінено',
    );
    return '$_temp0';
  }

  @override
  String get searchRedact => 'Позначити для приховування';

  @override
  String get searchRedactMark => 'Позначити';

  @override
  String get searchRedactMarkAll => 'Позначити всі';

  @override
  String get searchRedactHint =>
      'Позначки можна переглянути, доки ви не застосуєте приховування';

  @override
  String searchRedactMarked(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Позначено для приховування $count збігу',
      many: 'Позначено для приховування $count збігів',
      few: 'Позначено для приховування $count збіги',
      one: 'Позначено для приховування 1 збіг',
      zero: 'Уже позначено',
    );
    return '$_temp0';
  }

  @override
  String get searchResultsTitle => 'Результати пошуку';

  @override
  String get searchWholeWord => 'Слово цілком';

  @override
  String get shellControls => 'Елементи керування';

  @override
  String get shellDefaultAuthor => 'Автор за замовчуванням…';

  @override
  String get formXfaUnsupportedNotice =>
      'Ця форма використовує XFA, яку тут не можна заповнити, тому її поля не відображаються. Щоб заповнити її, відкрийте в застосунку з підтримкою форм XFA.';

  @override
  String get shellHighlightFormFields => 'Підсвічувати поля форми';

  @override
  String get shellKeyboardShortcutsMenu => 'Клавіатурні скорочення…';

  @override
  String get shellKeyboardShortcutsTitle => 'Клавіатурні скорочення';

  @override
  String get shellShortcutsSearchHint => 'Пошук скорочень';

  @override
  String shellShortcutsNoMatches(String query) {
    return 'Немає скорочень, що відповідають «$query»';
  }

  @override
  String get shellShortcutGroupSelect => 'Виділення';

  @override
  String get shellShortcutGroupMarkup => 'Розмітка';

  @override
  String get shellShortcutGroupDraw => 'Малювання';

  @override
  String get shellShortcutGroupShapes => 'Фігури';

  @override
  String get shellShortcutGroupInsert => 'Вставлення';

  @override
  String get shellShortcutGroupMeasure => 'Вимірювання';

  @override
  String get shellShortcutGroupEdit => 'Редагування';

  @override
  String get shellNotSet => 'Не встановлено';

  @override
  String get shellPageColor => 'Колір сторінки…';

  @override
  String get shellPageGrid => 'Сітка сторінок';

  @override
  String get shellViewPages => 'Сторінки';

  @override
  String get shellPanelAnnotations => 'Анотації';

  @override
  String get shellPanelBookmarks => 'Закладки';

  @override
  String get shellPanelPages => 'Сторінки';

  @override
  String get shellPanelProperties => 'Властивості';

  @override
  String get shellPanelSearchResults => 'Результати пошуку';

  @override
  String get shellPanels => 'Панелі';

  @override
  String get shellPressAKey => 'Натисніть клавішу';

  @override
  String get shellPressLetterKeyHint =>
      'Натисніть літерну клавішу або Delete, щоб очистити.';

  @override
  String get shellReflow => 'Переформатування';

  @override
  String get shellReflowText => 'Переформатувати текст';

  @override
  String get shellResetZoom => 'Скинути масштаб';

  @override
  String get shellSectionShell => 'Оболонка';

  @override
  String get shellSectionView => 'Перегляд';

  @override
  String get shellSettings => 'Налаштування';

  @override
  String get shellShowAnnotations => 'Показувати анотації';

  @override
  String get shellShowScrollbarChapters =>
      'Показувати розділи на смузі прокручування';

  @override
  String get shellTwoPageView => 'Розворот із двох сторінок';

  @override
  String get shellTwoPageCover => 'Показувати обкладинку окремо';

  @override
  String get shellTabHere => 'Вкладка тут';

  @override
  String get shellUnbound => 'Не призначено';

  @override
  String get shellZoom => 'Масштаб';

  @override
  String sidebarByAuthor(String author) {
    return 'від $author';
  }

  @override
  String get sidebarCancelSelection => 'Скасувати виділення';

  @override
  String get sidebarClearSearch => 'Очистити пошук';

  @override
  String get sidebarFilter => 'Фільтр анотацій';

  @override
  String get sidebarFilterType => 'Тип';

  @override
  String get sidebarFilterAuthor => 'Автор';

  @override
  String get sidebarFilterClear => 'Скинути фільтри';

  @override
  String get sidebarDeleteSelected => 'Видалити вибрані';

  @override
  String get sidebarDeleteSignature => 'Видалити підпис';

  @override
  String get sidebarLockAnnotation => 'Заблокувати';

  @override
  String get sidebarUnlockAnnotation => 'Розблокувати';

  @override
  String get sidebarMore => 'Більше';

  @override
  String get sidebarNoAnnotations => 'Немає анотацій';

  @override
  String get sidebarNoMatchingAnnotations => 'Немає відповідних анотацій';

  @override
  String sidebarPageHeader(int number) {
    return 'Сторінка $number';
  }

  @override
  String get sidebarRemoveSignatureBody =>
      'Це вилучить цифровий підпис з документа. Цю дію можна скасувати.';

  @override
  String sidebarRemoveSignatureBodyNamed(String name) {
    return 'Це вилучить цифровий підпис від «$name» з документа. Цю дію можна скасувати.';
  }

  @override
  String get sidebarRemoveSignatureTitle => 'Вилучити підпис?';

  @override
  String get sidebarReopen => 'Відкрити знову';

  @override
  String get sidebarReply => 'Відповісти';

  @override
  String get sidebarResolve => 'Вирішити';

  @override
  String get sidebarSearchHint => 'Пошук анотацій';

  @override
  String sidebarSelectedCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Вибрано $count',
      many: 'Вибрано $count',
      few: 'Вибрано $count',
      one: 'Вибрано $count',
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
  String get sidebarWriteReplyHint => 'Напишіть відповідь…';

  @override
  String get markupsTitle => 'Список позначок';

  @override
  String get markupsSearchHint => 'Пошук позначок';

  @override
  String get markupsEmpty => 'Позначок ще немає';

  @override
  String get markupsNoMatches => 'Немає відповідних позначок';

  @override
  String markupsCount(int shown, int total) {
    return '$shown з $total';
  }

  @override
  String get markupsReading => 'Читання позначок…';

  @override
  String get markupsSubject => 'Тема';

  @override
  String get markupsPageLabel => 'Мітка сторінки';

  @override
  String get markupsComment => 'Коментар';

  @override
  String get markupsStatus => 'Стан';

  @override
  String get markupsMeasurement => 'Вимірювання';

  @override
  String get markupsReplies => 'Відповіді';

  @override
  String get markupsLocked => 'Заблоковано';

  @override
  String get markupsCreated => 'Створено';

  @override
  String get markupsModified => 'Змінено';

  @override
  String get markupsValue => 'Значення';

  @override
  String get markupsUnit => 'Одиниця';

  @override
  String get markupsCurrentPage => 'Поточна сторінка';

  @override
  String get markupsSort => 'Сортування';

  @override
  String get markupsSortAscending => 'За зростанням';

  @override
  String get markupsSortDescending => 'За спаданням';

  @override
  String get markupsSetStatus => 'Установити стан';

  @override
  String get markupsExport => 'Експортувати CSV';

  @override
  String markupsExportShown(int count) {
    return 'Показані позначки ($count)';
  }

  @override
  String markupsExportAll(int count) {
    return 'Усі позначки ($count)';
  }

  @override
  String get sigTitle => 'Підпис';

  @override
  String get sigUseTrackpad => 'Використати трекпад';

  @override
  String get sigTrackpadHint =>
      'Малюйте одним пальцем на трекпаді. Коли закінчите, натисніть будь-яку клавішу.';

  @override
  String get signIdCreate => 'Створити';

  @override
  String get signIdEmail => 'Електронна пошта (необов’язково)';

  @override
  String get signIdName => 'Ім’я';

  @override
  String get signIdNameHint => 'Ваше ім’я, як воно має відображатися в підписі';

  @override
  String get signIdNameRequired => 'Уведіть ім’я';

  @override
  String get signIdOrganization => 'Організація (необов’язково)';

  @override
  String get signIdSelfSignedInfo =>
      'Це створює самопідписану особу. Підписи читатимуться як «підписано, дійсність невідома» в Adobe Acrobat та інших програмах для читання — так само, як їхні власні самопідписані ідентифікатори. Зелена позначка потребує платного, публічно довіреного центру сертифікації.';

  @override
  String get signIdTitle => 'Створити особу для підписування';

  @override
  String get stampBox => 'Прямокутник';

  @override
  String get stampCircle => 'Коло';

  @override
  String get stampCustomCaption => 'Власний штамп';

  @override
  String get stampDateFormat => 'Формат дати';

  @override
  String get stampDeleteComponent => 'Видалити вибраний компонент';

  @override
  String get stampDeleteStamp => 'Видалити штамп';

  @override
  String get stampEditStamp => 'Редагувати штамп';

  @override
  String get stampExport => 'Експортувати…';

  @override
  String get stampFieldDate => 'Дата';

  @override
  String get stampFieldDateTime => 'Дата й час';

  @override
  String get stampFieldTime => 'Час';

  @override
  String get stampFieldUsername => 'Ім’я користувача';

  @override
  String get stampFont => 'Шрифт';

  @override
  String get stampFontBold => 'Жирний';

  @override
  String get stampFontItalic => 'Курсив';

  @override
  String get stampHeight => 'Висота';

  @override
  String get stampImage => 'Зображення';

  @override
  String get stampImport => 'Імпортувати…';

  @override
  String get stampInsertField => 'Вставити поле';

  @override
  String get stampMoreColors => 'Більше кольорів…';

  @override
  String get stampNewStamp => 'Новий штамп…';

  @override
  String get stampNewStampTitle => 'Новий штамп';

  @override
  String get stampSavedToCollection => 'Збережено у штампи';

  @override
  String get stampSelectTextToEdit => 'Виберіть текст для редагування';

  @override
  String get stampSelectedText => 'Вибраний текст';

  @override
  String get stampSignature => 'Підпис';

  @override
  String get stampStamps => 'Штампи';

  @override
  String get stampText => 'Текст';

  @override
  String get stampTime12Hour => '12 год';

  @override
  String get stampTime24Hour => '24 год';

  @override
  String get stampTimeFormat => 'Формат часу';

  @override
  String get stampWidth => 'Ширина';

  @override
  String get takeoffArea => 'Площа';

  @override
  String get takeoffCount => 'Кількість';

  @override
  String get takeoffEmpty => 'Вимірювань поки що немає.';

  @override
  String takeoffGroupCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count групи',
      many: '$count груп',
      few: '$count групи',
      one: '$count група',
    );
    return '$_temp0';
  }

  @override
  String takeoffItemCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count елемента',
      many: '$count елементів',
      few: '$count елементи',
      one: '$count елемент',
    );
    return '$_temp0';
  }

  @override
  String get takeoffLength => 'Довжина';

  @override
  String get takeoffTitle => 'Обсяг робіт';

  @override
  String get tbAddInkAnnotation => 'Додати анотацію-малюнок';

  @override
  String get tbAlign => 'Вирівнювання';

  @override
  String get tbAlignBottom => 'Вирівняти по нижньому краю';

  @override
  String get tbAlignHorizontalCenters => 'Вирівняти по горизонтальних центрах';

  @override
  String get tbAlignLeft => 'Вирівняти ліворуч';

  @override
  String get tbAlignRight => 'Вирівняти праворуч';

  @override
  String get tbAlignTop => 'Вирівняти по верхньому краю';

  @override
  String get tbAlignVerticalCenters => 'Вирівняти по вертикальних центрах';

  @override
  String get tbAnnotationsFlattened => 'Анотації зведено у сторінки';

  @override
  String get tbApplyRedactionsMessage =>
      'Позначений вміст буде остаточно вилучено з документа. Це не можна скасувати.';

  @override
  String get tbApplyRedactionsTitle => 'Застосувати приховування?';

  @override
  String get tbApplyRedactionsTooltip =>
      'Застосувати приховування (незворотно)';

  @override
  String get tbFindToRedact => 'Знайти текст для приховування';

  @override
  String get tbAutosizeTextBox => 'Автопідбір розміру текстового поля (Alt+Z)';

  @override
  String get tbAutosizeTextFont => 'Підігнати шрифт до текстового поля';

  @override
  String get tbCalibrateScaleHint =>
      'Намалюйте лінію відомої довжини, щоб відкалібрувати масштаб.';

  @override
  String get tbCharSpacing => 'Міжсимвольний інтервал';

  @override
  String get tbCheckBoxOption => 'Прапорець';

  @override
  String get tbCheckMarksOnDocument => 'Позначки на документі';

  @override
  String get tbCropImage => 'Обрізати зображення';

  @override
  String get tbCroppingImage => 'Обрізання зображення';

  @override
  String get tbCropApply => 'Застосувати обрізання';

  @override
  String get tbCropCancel => 'Скасувати обрізання';

  @override
  String get tbCropReset => 'Скинути обрізання';

  @override
  String get tbColorLabel => 'Колір';

  @override
  String get tbColorProcessingTooltip =>
      'Обробка кольорів — знайти й замінити кольори вмісту сторінки';

  @override
  String tbColorsReplaced(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Замінено $count кольору',
      many: 'Замінено $count кольорів',
      few: 'Замінено $count кольори',
      one: 'Замінено 1 колір',
      zero: 'Відповідних кольорів не знайдено',
    );
    return '$_temp0';
  }

  @override
  String get tbConvertToCheckBox => 'Перетворити на прапорець';

  @override
  String get tbConvertToImageButton => 'Перетворити на кнопку із зображенням';

  @override
  String get tbConvertToTextField => 'Перетворити на текстове поле';

  @override
  String get tbCornerRadius => 'Радіус кута';

  @override
  String tbDeleteAnnotations(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Видалити $count анотації',
      many: 'Видалити $count анотацій',
      few: 'Видалити $count анотації',
      one: 'Видалити анотацію',
    );
    return '$_temp0';
  }

  @override
  String get tbDeleteElement => 'Видалити елемент';

  @override
  String get tbDeleteField => 'Видалити поле';

  @override
  String get tbDiscardDrawing => 'Відхилити малюнок';

  @override
  String get tbDistributeHorizontally => 'Розподілити горизонтально';

  @override
  String get tbDistributeVertically => 'Розподілити вертикально';

  @override
  String get tbDrawNewSignature => 'Намалювати новий підпис…';

  @override
  String get tbEditAnnotationText => 'Редагувати текст анотації';

  @override
  String get tbEditTextStyle => 'Редагувати текст і стиль';

  @override
  String get tbElement => 'Елемент';

  @override
  String get tbEraserSize => 'Розмір гумки';

  @override
  String get tbFieldActions => 'Дії поля';

  @override
  String get tbFieldName => 'Назва поля';

  @override
  String tbFieldNamed(String name) {
    return 'Поле: $name';
  }

  @override
  String get tbFieldValue => 'Значення поля';

  @override
  String get tbFill => 'Заливка';

  @override
  String get tbFingerDraws =>
      'Палець малює — торкніться, щоб натомість прокручувати';

  @override
  String get tbFingerScrolls =>
      'Палець прокручує (перо малює) — торкніться, щоб він малював';

  @override
  String get tbFlattenAnnotationsTooltip => 'Звести анотації у сторінки';

  @override
  String get tbFlattenForm => 'Звести форму';

  @override
  String get tbFlattenFormBakeValues =>
      'Звести форму — закріпити значення у сторінках';

  @override
  String get tbFlattenLabel => 'Звести';

  @override
  String get tbFont => 'Шрифт';

  @override
  String get tbFontSize => 'Розмір шрифту';

  @override
  String get tbFontWidth => 'Ширина шрифту';

  @override
  String get tbFormFieldsFlattened => 'Поля форми зведено у сторінки';

  @override
  String get tbGroupDraw => 'Малювання';

  @override
  String get tbGroupEdit => 'Редагування';

  @override
  String get tbGroupInsert => 'Вставлення';

  @override
  String get tbGroupMarkup => 'Розмітка';

  @override
  String get tbGroupMeasure => 'Вимірювання';

  @override
  String get tbGroupSelect => 'Виділення';

  @override
  String get tbGroupShapes => 'Фігури';

  @override
  String get tbImageButtonOption => 'Кнопка із зображенням';

  @override
  String get tbLineEnd => 'Кінець лінії';

  @override
  String get tbLineSpacing => 'Міжрядковий інтервал';

  @override
  String get tbLineStart => 'Початок лінії';

  @override
  String get tbLineType => 'Тип лінії';

  @override
  String get tbManageStamps => 'Керувати штампами…';

  @override
  String get tbMarkupHighlight => 'Виділення';

  @override
  String get tbMarkupHighlightTip => 'Виділити виділене';

  @override
  String get tbMarkupSquiggly => 'Хвиляста лінія';

  @override
  String get tbMarkupSquigglyTip => 'Хвиляста лінія під виділеним';

  @override
  String get tbMarkupStrikeOut => 'Закреслити';

  @override
  String get tbMarkupStrikeOutTip => 'Закреслити виділене';

  @override
  String get tbMarkupUnderline => 'Підкреслення';

  @override
  String get tbMarkupUnderlineTip => 'Підкреслити виділене';

  @override
  String get tbMoreColors => 'Більше кольорів…';

  @override
  String get tbNameArrow => 'Стрілка';

  @override
  String get tbNameCallout => 'Виноска';

  @override
  String get tbNameCloudCallout => 'Хмароподібна виноска';

  @override
  String get tbNameCloudPolygon => 'Хмароподібний багатокутник';

  @override
  String get tbNameCount => 'Підрахунок';

  @override
  String get tbNameDigitalSignature => 'Цифровий підпис';

  @override
  String get tbNameDraw => 'Малювати';

  @override
  String get tbNameEllipse => 'Еліпс';

  @override
  String get tbNameEraser => 'Стерти штрихи малюнка';

  @override
  String get tbNameHand => 'Рука';

  @override
  String get tbNameHighlight => 'Виділення';

  @override
  String get tbNameImage => 'Зображення';

  @override
  String get tbNameLine => 'Лінія';

  @override
  String get tbNameMeasureAngle => 'Виміряти кут';

  @override
  String get tbNameMeasureArc => 'Виміряти довжину дуги';

  @override
  String get tbNameMeasureCustom => 'Власний розмір (ввести значення)';

  @override
  String get tbNameMeasureArea => 'Виміряти площу';

  @override
  String get tbNameMeasureDistance => 'Виміряти відстань';

  @override
  String get tbNameMeasurePerimeter => 'Виміряти периметр';

  @override
  String get tbNameMeasureSlope => 'Виміряти ухил (підйом/пробіг)';

  @override
  String get tbNameMeasureVolume => 'Виміряти об’єм (площа × глибина)';

  @override
  String get tbNameNote => 'Нотатка';

  @override
  String get tbNamePolygon => 'Багатокутник';

  @override
  String get tbNamePolyline => 'Ламана лінія';

  @override
  String get tbNameRectangle => 'Прямокутник';

  @override
  String get tbNameSelect => 'Виділити';

  @override
  String get tbNameSignature => 'Підпис';

  @override
  String get tbNameStamp => 'Штамп';

  @override
  String get tbNameTextBox => 'Текстове поле';

  @override
  String get tbNewFieldType =>
      'Тип нового поля — перетягніть на сторінці, щоб додати його';

  @override
  String get tbNoAnnotationsToFlatten => 'Немає анотацій для зведення';

  @override
  String get tbNoCustomStamps => 'Немає власних штампів';

  @override
  String get tbNoFormFieldsToFlatten => 'Немає полів форми для зведення';

  @override
  String get tbNoRedactionsToApply => 'Немає позначок для приховування';

  @override
  String get tbNoteTitle => 'Нотатка';

  @override
  String get tbOpacity => 'Непрозорість';

  @override
  String get tbOutline => 'Контур';

  @override
  String get tbPatternScale => 'Масштаб візерунка';

  @override
  String get tbPickColorFromPage => 'Вибрати колір зі сторінки';

  @override
  String get tbRedactAsImages =>
      'Замінити сторінки з прихованим вмістом зображеннями';

  @override
  String get tbRedactAsImagesDetail =>
      'Найнадійніше: від цих сторінок залишаться лише зображення. Текст на них не можна буде виділити чи знайти. Файл збільшиться.';

  @override
  String get tbRedactionsApplied => 'Приховування застосовано';

  @override
  String get tbRedoShortcut => 'Повторити (⇧⌘Z)';

  @override
  String get tbReflowFailed =>
      'Не вдалося переформатувати — це не одноколонковий абзац, який цей інструмент може переверстати. Спробуйте натомість «Замінити текст».';

  @override
  String get tbConvertToFreeText => 'Перетворити на текстове поле';

  @override
  String get tbReflowParagraph => 'Переформатувати абзац';

  @override
  String get tbRenameField => 'Перейменувати поле';

  @override
  String get tbRenameFieldEllipsis => 'Перейменувати поле…';

  @override
  String get tbReplaceImage => 'Замінити зображення';

  @override
  String get tbReplaceImageFailed => 'Не вдалося замінити зображення';

  @override
  String get tbReplaceText => 'Замінити текст';

  @override
  String get tbSaveImage => 'Зберегти зображення';

  @override
  String get tbSaveShortcut => 'Зберегти… (⌘S / Ctrl+S)';

  @override
  String get tbScale => 'Масштаб';

  @override
  String get tbSelectTextForMarkup =>
      'Виберіть текст, щоб скористатися розміткою';

  @override
  String tbSelectionCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Вибрано $count',
      many: 'Вибрано $count',
      few: 'Вибрано $count',
      one: 'Виділення',
    );
    return '$_temp0';
  }

  @override
  String get tbSetEllipsis => 'Установити…';

  @override
  String get tbStamp => 'Штамп';

  @override
  String get tbStampText => 'Текст штампа';

  @override
  String get tbStrokeOpacityFont => 'Обведення, непрозорість, шрифт';

  @override
  String get tbStrokeWidthLabel => 'Товщина обведення';

  @override
  String tbStrokeWidthPreset(String width) {
    return 'Обведення $width';
  }

  @override
  String get tbStyle => 'Стиль';

  @override
  String get tbTakeoffTotals => 'Підсумки обсягу робіт';

  @override
  String get tbTextBorder => 'Рамка тексту';

  @override
  String get tbTextColour => 'Колір тексту';

  @override
  String get tbTextFieldOption => 'Текстове поле';

  @override
  String get tbTextFill => 'Заливка тексту';

  @override
  String get tbTextStyleEllipsis => 'Стиль тексту…';

  @override
  String get tbTextTitle => 'Текст';

  @override
  String get tbTipCallout =>
      'Виноска — перетягніть від точки туди, де має бути поле';

  @override
  String get tbTipCloudCallout =>
      'Хмароподібна виноска — обведіть область хмарою, потім введіть нотатку';

  @override
  String get tbTipContent => 'Редагувати вміст сторінки';

  @override
  String get tbTipCount =>
      'Підрахунок — торкайтеся, щоб ставити позначки й підраховувати їх';

  @override
  String get tbTipDigitalSignature =>
      'Цифровий підпис — перетягніть поле, щоб розмістити й підписати';

  @override
  String get tbTipForm =>
      'Поля форми — торкніться, щоб вибрати, торкніться двічі, щоб заповнити, перетягніть, щоб додати';

  @override
  String get tbTipHighlightDraw => 'Виділення — малюйте від руки';

  @override
  String get tbTipImage =>
      'Зображення — торкніться, щоб розмістити, або перетягніть поле';

  @override
  String get tbTipMeasureAngle => 'Виміряти кут — клацніть три точки';

  @override
  String get tbTipMeasureArc => 'Виміряти довжину дуги — клацніть три точки';

  @override
  String get tbTipRedact =>
      'Приховати — виділіть ділянку перетягуванням і застосуйте приховування';

  @override
  String get tbTipSignature =>
      'Підпис — торкніться сторінки, щоб розмістити його';

  @override
  String get tbTipSnapshot =>
      'Знімок — перетягніть область, щоб захопити її (вставляється назад як вектор)';

  @override
  String get tbToolContent => 'Вміст';

  @override
  String get tbToolForm => 'Форма';

  @override
  String get tbToolRedact => 'Приховати';

  @override
  String get tbToolSnapshot => 'Знімок';

  @override
  String get tbTools => 'Інструменти';

  @override
  String get tbTotals => 'Підсумки';

  @override
  String get tbTypeTextEachTime => 'Уводити текст щоразу';

  @override
  String get tbUnderline => 'Підкреслення';

  @override
  String get tbUndoShortcut => 'Відмінити (⌘Z)';

  @override
  String get textStyleFont => 'Шрифт';

  @override
  String get textStyleFontSize => 'Розмір шрифту';

  @override
  String get textStyleKeep => 'залишити';

  @override
  String get textStyleStyle => 'Стиль';

  @override
  String get textStyleText => 'Текст';

  @override
  String get textStyleTextFill => 'Заливка тексту';

  @override
  String get textStyleTitle => 'Редагувати текст і стиль';

  @override
  String get thumbAddPage => 'Додати сторінку';

  @override
  String get thumbClearSelection => 'Очистити виділення';

  @override
  String thumbCopyPages(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Копіювати $count сторінки',
      many: 'Копіювати $count сторінок',
      few: 'Копіювати $count сторінки',
      one: 'Копіювати сторінку',
    );
    return '$_temp0';
  }

  @override
  String get thumbCopySelectedPages => 'Копіювати вибрані сторінки';

  @override
  String thumbCutPages(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Вирізати $count сторінки',
      many: 'Вирізати $count сторінок',
      few: 'Вирізати $count сторінки',
      one: 'Вирізати сторінку',
    );
    return '$_temp0';
  }

  @override
  String get thumbCutSelectedPages => 'Вирізати вибрані сторінки';

  @override
  String thumbDeletePages(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Видалити $count сторінки',
      many: 'Видалити $count сторінок',
      few: 'Видалити $count сторінки',
      one: 'Видалити сторінку',
    );
    return '$_temp0';
  }

  @override
  String get thumbDeleteSelectedPages => 'Видалити вибрані сторінки';

  @override
  String thumbDuplicatePages(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Дублювати $count сторінки',
      many: 'Дублювати $count сторінок',
      few: 'Дублювати $count сторінки',
      one: 'Дублювати сторінку',
    );
    return '$_temp0';
  }

  @override
  String get thumbExportPagesEllipsis => 'Експортувати сторінки…';

  @override
  String thumbExportPagesMenu(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Експортувати $count сторінки…',
      many: 'Експортувати $count сторінок…',
      few: 'Експортувати $count сторінки…',
      one: 'Експортувати сторінку…',
    );
    return '$_temp0';
  }

  @override
  String get thumbExportSelectedPages => 'Експортувати вибрані сторінки';

  @override
  String get thumbInsertBlankAfter => 'Вставити порожню сторінку після';

  @override
  String get thumbInsertBlankBefore => 'Вставити порожню сторінку перед';

  @override
  String get thumbInsertFileFailed => 'Не вдалося вставити цей файл.';

  @override
  String get thumbInsertPdf => 'Вставити PDF…';

  @override
  String get thumbPageActions => 'Дії зі сторінкою';

  @override
  String thumbPageNumber(int number) {
    return 'Сторінка $number';
  }

  @override
  String get thumbPages => 'Сторінки';

  @override
  String thumbPastePages(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Вставити $count сторінки',
      many: 'Вставити $count сторінок',
      few: 'Вставити $count сторінки',
      one: 'Вставити сторінку',
    );
    return '$_temp0';
  }

  @override
  String get thumbRotate180 => 'Повернути на 180°';

  @override
  String get thumbRotateLeft => 'Повернути ліворуч';

  @override
  String get thumbRotatePageRight => 'Повернути сторінку праворуч';

  @override
  String get thumbRotateRight => 'Повернути праворуч';

  @override
  String get thumbRotateSelectedLeft => 'Повернути вибрані сторінки ліворуч';

  @override
  String get thumbRotateSelectedRight => 'Повернути вибрані сторінки праворуч';

  @override
  String thumbSelectedCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Вибрано $count',
      many: 'Вибрано $count',
      few: 'Вибрано $count',
      one: 'Вибрано $count',
    );
    return '$_temp0';
  }

  @override
  String get undo => 'Відмінити';

  @override
  String get viewerEditFontUnsafe =>
      'Цей шрифт або кодування PDF не можна безпечно редагувати.';

  @override
  String get viewerEditNeedsSinglePage =>
      'Редагування потребує виділення на одній сторінці.';

  @override
  String get viewerEditNotEditableRun =>
      'Це виділення не є одним придатним для редагування текстовим фрагментом вмісту сторінки.';

  @override
  String get viewerEditStyleUnchangeable =>
      'Цей шрифт PDF можна перевводити, але його стиль змінити не можна.';

  @override
  String get viewerEditTextStyle => 'Редагувати текст і стиль';

  @override
  String get viewerMarkup => 'Розмітка';

  @override
  String get viewerMarkupHighlight => 'Виділення';

  @override
  String get viewerMarkupSquiggly => 'Хвиляста лінія';

  @override
  String get viewerMarkupStrikeOut => 'Закреслити';

  @override
  String get viewerMarkupUnderline => 'Підкреслення';

  @override
  String get viewerSelectAll => 'Виділити все';

  @override
  String get annotationLibraryTitle => 'Бібліотека анотацій';

  @override
  String get annotationLibraryEmpty => 'Немає збережених анотацій.';

  @override
  String get annotationLibraryHelp =>
      'Виберіть підтримувану анотацію й у її меню натисніть «Зберегти до бібліотеки анотацій». Посилання та поля форм зберегти не можна.';

  @override
  String get annotationLibrarySave => 'Зберегти до бібліотеки анотацій';

  @override
  String get annotationLibrarySaveTitle => 'Зберегти анотацію';

  @override
  String get annotationLibraryRenameTitle => 'Перейменувати елемент бібліотеки';

  @override
  String get annotationLibrarySearchHint => 'Пошук у бібліотеці';

  @override
  String get annotationLibraryNoMatches => 'Відповідних анотацій немає.';

  @override
  String get annotationLibraryUngrouped => 'Без групи';

  @override
  String get annotationLibraryChooseGroup => 'Перемістити до групи';

  @override
  String get annotationLibraryNewGroup => 'Нова група…';

  @override
  String get annotationLibraryGroupTitle => 'Нова група анотацій';

  @override
  String get annotationLibraryRenameGroupTitle =>
      'Перейменувати групу анотацій';

  @override
  String get annotationLibraryRemoveGroup => 'Видалити групу';

  @override
  String get annotationLibraryPlacementHint =>
      'Клацніть сторінку, щоб розмістити. Натисніть Escape, щоб скасувати.';

  @override
  String get annotationLibraryCustomStamps => 'Користувацькі штампи…';

  @override
  String get signatureLibraryManage => 'Керувати підписами';

  @override
  String get signatureLibraryRenameTitle => 'Перейменувати підпис';

  @override
  String get signatureLibraryEmpty => 'Немає збережених підписів.';

  @override
  String get splitTitle => 'Розділити PDF…';

  @override
  String get splitHelp =>
      'Введіть діапазони сторінок через кому. Для кожного діапазону буде створено окремий PDF.';

  @override
  String get splitRanges => 'Діапазони сторінок';

  @override
  String splitInvalidRanges(int count) {
    return 'Укажіть сторінки від 1 до $count через кому. Діапазони мають бути за зростанням.';
  }

  @override
  String get splitConfirm => 'Розділити';

  @override
  String get splitFailed => 'Не вдалося розділити цей PDF.';

  @override
  String get guidesSnapHint =>
      'Прив’язка до країв і центрів анотацій • Утримуйте Alt, щоб пропустити';

  @override
  String get tbToolContentDelete => 'Стерти';

  @override
  String get tbTipContentDelete =>
      'Видалити вміст — намалюйте прямокутник або натисніть вершини багатокутника й завершіть подвійним клацанням';

  @override
  String get menuConvertToRadioGroup => 'Перетворити на групу перемикачів';

  @override
  String get menuConvertToComboBox => 'Перетворити на поле зі списком';

  @override
  String get menuConvertToListBox => 'Перетворити на список';

  @override
  String get menuConvertToSignatureField => 'Перетворити на поле підпису';

  @override
  String get menuEditOptions => 'Змінити варіанти…';

  @override
  String get menuAddRadioButton => 'Додати кнопку до групи';

  @override
  String get formOptionsTitle => 'Параметри поля';

  @override
  String get formOptionsExportValue => 'Значення експорту';

  @override
  String get formOptionsDisplayText => 'Відображуваний текст';

  @override
  String get formOptionsAllowCustomText => 'Дозволити власний текст';

  @override
  String get formOptionsMultiSelect => 'Дозволити множинний вибір';

  @override
  String get searchFieldHint => 'Пошук';

  @override
  String progressiveOpenFailed(String error) {
    return 'Не вдалося відкрити документ: $error';
  }

  @override
  String get pageRangeExportTitle => 'Експорт сторінок';

  @override
  String get pageRangeExportConfirm => 'Експортувати';

  @override
  String get textStyleKeepFont => 'Не змінювати';

  @override
  String get guidesDialogTitle => 'Напрямні, прив’язка та лінійки';

  @override
  String get guidesSmartAlignment => 'Розумні напрямні вирівнювання';

  @override
  String get guidesPageRulers => 'Лінійки сторінки';

  @override
  String get guidesPageRulersHint =>
      'Показувати розміри в пунктах біля країв сторінки';

  @override
  String get guidesVerticalCursorLine => 'Вертикальна лінія курсора';

  @override
  String get guidesHorizontalCursorLine => 'Горизонтальна лінія курсора';

  @override
  String get guidesSnapToGrid => 'Прив’язка до сітки';

  @override
  String get guidesSnapToGridHint => 'Утримуйте Alt, щоб вимкнути прив’язку';

  @override
  String get guidesShowGrid => 'Показувати лінії сітки';

  @override
  String get guidesShowGridHint => 'Лише на екрані; не додається до PDF';

  @override
  String get guidesGridSpacing => 'Крок сітки';

  @override
  String guidesGridSpacingValue(String value) {
    return '$value пт';
  }

  @override
  String get shellCursorGuidesAndGrid => 'Напрямні курсора та сітка';

  @override
  String get commandSaveAs => 'Зберегти як…';

  @override
  String get dialogDismiss => 'Закрити';

  @override
  String get insertPagesTitle => 'Вставити сторінки';

  @override
  String get insertPagesFiles => 'Файли';

  @override
  String get insertPagesAddFiles => 'Додати файли…';

  @override
  String get insertPagesSortByName => 'Сортувати за назвою';

  @override
  String get insertPagesNoFiles =>
      'Додайте один або кілька PDF для вставлення.';

  @override
  String insertPagesOpenFailed(String names) {
    return 'Не вдалося відкрити $names. Можливо, файл пошкоджено або захищено паролем.';
  }

  @override
  String insertPagesFilePageCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count сторінки',
      many: '$count сторінок',
      few: '$count сторінки',
      one: '$count сторінка',
    );
    return '$_temp0';
  }

  @override
  String get insertPagesMoveUp => 'Вгору';

  @override
  String get insertPagesMoveDown => 'Вниз';

  @override
  String get insertPagesRemoveFile => 'Прибрати зі списку';

  @override
  String get insertPagesRange => 'Сторінки';

  @override
  String get insertPagesRangeHint => 'Усі (напр. 1-3, 7)';

  @override
  String insertPagesRangeInvalid(int count) {
    return 'Використовуйте сторінки 1–$count, напр. 1-3, 7';
  }

  @override
  String get insertPagesSubsetAll => 'Усі сторінки';

  @override
  String get insertPagesSubsetOdd => 'Непарні сторінки';

  @override
  String get insertPagesSubsetEven => 'Парні сторінки';

  @override
  String get insertPagesReverse => 'Зворотний порядок';

  @override
  String get insertPagesPlacement => 'Розташування';

  @override
  String get insertPagesBefore => 'Перед';

  @override
  String get insertPagesAfter => 'Після';

  @override
  String get insertPagesFirstPage => 'Перша сторінка';

  @override
  String get insertPagesLastPage => 'Остання сторінка';

  @override
  String get insertPagesPage => 'Сторінка';

  @override
  String get insertPagesPageNumber => 'Номер сторінки';

  @override
  String insertPagesOfCount(int count) {
    return 'з $count';
  }

  @override
  String insertPagesPageInvalid(int count) {
    return 'Введіть 1–$count';
  }

  @override
  String get insertPagesInterleave => 'Чергувати сторінки';

  @override
  String get insertPagesInterleaveHelp =>
      'Чергує вставлені й наявні сторінки починаючи з вибраного місця — наприклад, щоб об’єднати окремо відскановані непарні й парні сторінки.';

  @override
  String get insertPagesRunInserted => 'Вставлених сторінок за раз';

  @override
  String get insertPagesRunExisting => 'Сторінок документа між ними';

  @override
  String get insertPagesIncludeBookmarks => 'Додати закладки';

  @override
  String get insertPagesBookmarkFiles => 'Додати закладку для кожного файлу';

  @override
  String insertPagesSummary(int inserted, int total) {
    String _temp0 = intl.Intl.pluralLogic(
      inserted,
      locale: localeName,
      other: 'Буде вставлено $inserted сторінки',
      many: 'Буде вставлено $inserted сторінок',
      few: 'Буде вставлено $inserted сторінки',
      one: 'Буде вставлено $inserted сторінку',
    );
    String _temp1 = intl.Intl.pluralLogic(
      total,
      locale: localeName,
      other: '$total сторінки',
      many: '$total сторінок',
      few: '$total сторінки',
      one: '$total сторінка',
    );
    return '$_temp0 — у документі стане $_temp1.';
  }

  @override
  String get insertPagesConfirm => 'Вставити';

  @override
  String get shellBakePageColor => 'Зберігати колір сторінки у файлі';

  @override
  String get pageColorNotBakedSigned =>
      'Колір сторінки не збережено у файлі: зміна сторінок зробить його підписи недійсними.';

  @override
  String get table => 'Таблиця';

  @override
  String get tableEdit => 'Змінити таблицю';

  @override
  String get tableRows => 'Рядки';

  @override
  String get tableColumns => 'Стовпці';

  @override
  String get tableStyle => 'Стиль таблиці';

  @override
  String get tableStyleHint => 'Застосовується до всієї таблиці.';

  @override
  String get tableBackgroundColor => 'Колір тла';

  @override
  String get tableHeaderColor => 'Колір заголовка';

  @override
  String get tableTextColor => 'Колір шрифту';

  @override
  String get tableGridLines => 'Лінії сітки';

  @override
  String get tableGridColor => 'Колір сітки';

  @override
  String get tableGridWidth => 'Товщина сітки';

  @override
  String get tableHeaderRow => 'Рядок заголовків';

  @override
  String get tableColumnWidth => 'Ширина стовпця';

  @override
  String get tableRowHeight => 'Висота рядка';

  @override
  String get tableSelectionHint =>
      'Натисніть клітинку для редагування; Shift і клацання виділяють діапазон. Копіювання та вставлення обмінюються значеннями клітинок з Excel.';

  @override
  String get tableClipboardError =>
      'Таблиця в буфері обміну некоректна або перевищує 500 рядків, 100 стовпців чи 20 000 клітинок.';

  @override
  String get duplicate => 'Дублювати';

  @override
  String thumbResizePages(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Змінити розмір $count сторінки…',
      many: 'Змінити розмір $count сторінок…',
      few: 'Змінити розмір $count сторінок…',
      one: 'Змінити розмір $count сторінки…',
    );
    return '$_temp0';
  }

  @override
  String thumbFlattenPages(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Звести $count сторінки',
      many: 'Звести $count сторінок',
      few: 'Звести $count сторінки',
      one: 'Звести сторінку',
    );
    return '$_temp0';
  }

  @override
  String pageResizeTitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Змінити розмір $count сторінки',
      many: 'Змінити розмір $count сторінок',
      few: 'Змінити розмір $count сторінок',
      one: 'Змінити розмір $count сторінки',
    );
    return '$_temp0';
  }

  @override
  String get pageResizeSize => 'Розмір сторінки';

  @override
  String get pageResizeCustom => 'Власний';

  @override
  String get pageResizePortrait => 'Книжкова';

  @override
  String get pageResizeLandscape => 'Альбомна';

  @override
  String get pageResizeWidth => 'Ширина';

  @override
  String get pageResizeHeight => 'Висота';

  @override
  String get pageResizeScaleToFit => 'Масштабувати вміст за розміром';

  @override
  String get pageCropToContent => 'Обрізати за вмістом…';

  @override
  String get pageCropScanning => 'Перевірка сторінок…';

  @override
  String get pageCropNothing =>
      'Не знайдено порожніх полів, які можна безпечно обрізати.';

  @override
  String get pageCropExplanation =>
      'Обрізання приховує порожні поля, не змінюючи масштаб і не видаляючи вміст.';

  @override
  String get pageResizeKeepSize => 'Зберегти розмір вмісту';

  @override
  String get pageResizeConfirm => 'Змінити розмір';

  @override
  String get pageResizeInvalid =>
      'Введіть ширину й висоту від 0 до 200 дюймів.';

  @override
  String get thumbArrangePages => 'Змінити порядок сторінок…';

  @override
  String get pageArrangeTitle => 'Змінити порядок сторінок';

  @override
  String pageArrangeSelected(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count вибраної сторінки',
      many: '$count вибраних сторінок',
      few: '$count вибрані сторінки',
      one: '$count вибрана сторінка',
    );
    return '$_temp0';
  }

  @override
  String get pageArrangeAll => 'Усі сторінки';

  @override
  String get pageArrangeReverse => 'Зворотний порядок';

  @override
  String get pageArrangeReverseHint => 'Остання сторінка першою.';

  @override
  String get pageArrangeInterleave => 'Чергувати половини';

  @override
  String get pageArrangeInterleaveHint =>
      'Чергує першу половину з другою, по одній сторінці.';

  @override
  String get pageArrangeInterleaveReversed =>
      'Чергувати, друга половина у зворотному порядку';

  @override
  String get pageArrangeInterleaveReversedHint =>
      'Збирає двобічне сканування, звороти якого йшли від останнього до першого.';

  @override
  String get pageArrangeSeparate => 'Розділити непарні й парні';

  @override
  String get pageArrangeSeparateHint =>
      'Спочатку непарні позиції, потім парні. Скасовує чергування.';

  @override
  String pageArrangePreview(String pages) {
    return 'Новий порядок: $pages';
  }

  @override
  String get pageArrangeUnchanged => 'Для цих сторінок нічого не зміниться.';

  @override
  String get pageArrangeConfirm => 'Змінити порядок';

  @override
  String get tbBarGrip =>
      'Перетягніть, щоб закріпити, або натисніть, щоб вибрати місце';

  @override
  String get tbDockTop => 'Згори';

  @override
  String get tbDockBottom => 'Знизу';

  @override
  String get tbDockLeft => 'Ліворуч';

  @override
  String get tbDockRight => 'Праворуч';

  @override
  String get tbDockWithMainToolbar => 'З основною панеллю';

  @override
  String get tbStyleInToolBars => 'Усередині панелей інструментів';

  @override
  String get tbSeparateStyleBar => 'Окрема панель стилю';

  @override
  String get tbToolbarLayout => 'Розташування панелей';

  @override
  String get tbToolbarLayoutMain => 'Основна панель';

  @override
  String get tbToolbarLayoutStyle => 'Налаштування стилю';

  @override
  String get tbToolbarLayoutStyleHint =>
      'Панель стилю тримає колір, обведення, прозорість і шрифт в одному місці для кожного інструмента й виділення.';

  @override
  String get tbToolbarLayoutToolBars => 'Панелі інструментів';

  @override
  String get tbToolbarLayoutToolBarsHint =>
      'Панель, закріплена біля краю, лишається там відкритою. З основною панеллю вона відкривається, коли ви вибираєте її групу.';

  @override
  String get tbToolbarLayoutReset => 'Скинути розташування';

  @override
  String get tbToolbarMode => 'Панелі інструментів';

  @override
  String get tbToolbarDocked => 'Закріплені біля країв';

  @override
  String get tbToolbarFloating => 'Плавають над сторінкою';

  @override
  String get tbFloatingToolbar => 'Плавати над сторінкою';

  @override
  String get tbPropertiesHint =>
      'Виберіть інструмент або виділіть позначку, щоб побачити її властивості';

  @override
  String get tbToolbarLayoutPropertiesHint =>
      'Панель властивостей показує в одному місці дії виділення, параметри й стиль інструмента.';

  @override
  String get tbFloatingToolbars => 'Плаваючі панелі';

  @override
  String get tbFloatingToolbarsHint =>
      'Показувати панелі інструментів над сторінкою, а не закріплювати біля країв вікна';

  @override
  String get tbPackToolbars => 'Щільно розміщувати панелі інструментів';

  @override
  String get tbPackToolbarsHint =>
      'Заповнює порожнечі в попередніх рядах, щоб закріплені панелі займали менше місця. Порядок панелей може змінюватися.';

  @override
  String get tbMainInHeader => 'Головна панель у заголовку';

  @override
  String get tbMainInHeaderHint =>
      'Показувати скасування, повтор, «Руку» та «Виділення» поруч із пошуком, коли панелі закріплені вгорі.';

  @override
  String get tbShowToolbarNames => 'Показувати назви панелей';

  @override
  String get tbShowToolbarNamesHint =>
      'Підписувати кожну закріплену панель («Позначки», «Малювання»…) поруч з її інструментами. Без підписів економиться місце; назви лишаються в підказках.';

  @override
  String get tbCustomizeToolbars => 'Налаштувати панелі інструментів';

  @override
  String get tbCustomizeToolbarsHint =>
      'Показати маркери, щоб перетягувати панелі до іншого краю або змінювати їх порядок. Після завершення натисніть «Готово».';

  @override
  String get tbMoveEarlier => 'Перемістити раніше';

  @override
  String get tbMoveLater => 'Перемістити пізніше';
}
