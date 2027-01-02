// ignore_for_file: deprecated_member_use

// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'dart_pdf_editor_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Dutch Flemish (`nl`).
class DartPdfEditorLocalizationsNl extends DartPdfEditorLocalizations {
  DartPdfEditorLocalizationsNl([String locale = 'nl']) : super(locale);

  @override
  String get textVerticalAlign => 'Verticaal uitlijnen';

  @override
  String get textAlignTop => 'Tekst boven uitlijnen';

  @override
  String get textAlignMiddle => 'Tekst verticaal centreren';

  @override
  String get textAlignBottom => 'Tekst onder uitlijnen';

  @override
  String get add => 'Toevoegen';

  @override
  String get annotCaret => 'Invoegteken';

  @override
  String get annotCircle => 'Cirkel';

  @override
  String get annotFileAttachment => 'Bijlage';

  @override
  String get annotFreeText => 'Tekstvak';

  @override
  String get annotHighlight => 'Markering';

  @override
  String get annotInk => 'Inkt';

  @override
  String get annotLine => 'Lijn';

  @override
  String get annotLink => 'Koppeling';

  @override
  String get annotPolygon => 'Veelhoek';

  @override
  String get annotPolyline => 'Polylijn';

  @override
  String get annotRedact => 'Redactie';

  @override
  String get annotSquare => 'Vierkant';

  @override
  String get annotSquiggly => 'Golflijn';

  @override
  String get annotStamp => 'Stempel';

  @override
  String get annotStrikeOut => 'Doorhalen';

  @override
  String get annotText => 'Notitie';

  @override
  String get notePopupKeepOpen => 'Open houden';

  @override
  String get annotUnderline => 'Onderstreping';

  @override
  String get annotWidget => 'Formulierveld';

  @override
  String get apply => 'Toepassen';

  @override
  String get bookmarkAdd => 'Bladwijzer toevoegen';

  @override
  String get bookmarkAddChild => 'Onderliggende bladwijzer toevoegen';

  @override
  String get bookmarkCollapse => 'Samenvouwen';

  @override
  String get bookmarkDelete => 'Bladwijzer verwijderen';

  @override
  String get bookmarkEdit => 'Bladwijzer bewerken';

  @override
  String get bookmarkEmpty => 'Geen bladwijzers';

  @override
  String get bookmarkExpand => 'Uitvouwen';

  @override
  String get bookmarkExpandedByDefault => 'Standaard uitgevouwen';

  @override
  String get bookmarkNoDestination => 'Geen bestemming';

  @override
  String get bookmarkPageFieldLabel => 'Pagina';

  @override
  String bookmarkPageLabel(int number) {
    return 'Pagina $number';
  }

  @override
  String bookmarkPageRangeHint(int count) {
    return '1-$count';
  }

  @override
  String get bookmarkTitle => 'Bladwijzers';

  @override
  String get bookmarkTitleLabel => 'Titel';

  @override
  String get bookmarkUntitled => 'Naamloos';

  @override
  String get cancel => 'Annuleren';

  @override
  String get clear => 'Wissen';

  @override
  String get close => 'Sluiten';

  @override
  String get colorApplyingChanges => 'Kleurwijzigingen toepassen…';

  @override
  String get colorColorFormat => 'Kleurindeling';

  @override
  String get colorColorTitle => 'Kleur';

  @override
  String colorColorsSelected(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count kleuren geselecteerd',
      one: '$count kleur geselecteerd',
    );
    return '$_temp0';
  }

  @override
  String get colorDocumentColors => 'Documentkleuren';

  @override
  String get colorFillColors => 'Vulkleuren';

  @override
  String get colorFind => 'Zoeken';

  @override
  String get colorInDocument => 'In document';

  @override
  String get colorNoColorsFound => 'Nog geen kleuren gevonden';

  @override
  String get colorNoPageContentColors => 'Geen pagina-inhoudkleuren gevonden';

  @override
  String get colorPalette => 'Palet';

  @override
  String get colorPickColor => 'Kleur kiezen';

  @override
  String get colorProcessingTitle => 'Kleurverwerking';

  @override
  String get colorRecent => 'Recent';

  @override
  String get colorReplace => 'Vervangen';

  @override
  String get colorReplaceWithTransparent => 'Vervangen door transparant';

  @override
  String get colorScanning => 'Scannen…';

  @override
  String colorScanningProgress(int progress, int total) {
    return 'Scannen $progress / $total';
  }

  @override
  String colorSelectedPages(int count) {
    return 'Geselecteerde pagina\'s ($count)';
  }

  @override
  String get colorStrokeColors => 'Lijnkleuren';

  @override
  String get colorTolerance => 'Tolerantie';

  @override
  String get colorTransparent => 'Transparant';

  @override
  String get colorWholeDocument => 'Hele document';

  @override
  String get compareAdded => 'Toegevoegd';

  @override
  String get compareAfter => 'Na';

  @override
  String get compareAlignAllPages => 'Op alle pagina’s gebruiken';

  @override
  String get compareAlignAutomatic => 'Automatisch';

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

    return 'Grootte $scaleString%, $distanceString mm verplaatst';
  }

  @override
  String get compareAllHidden => 'Alle wijzigingen verborgen';

  @override
  String get compareBefore => 'Voor';

  @override
  String compareChangeCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count wijzigingen',
      one: '1 wijziging',
    );
    return '$_temp0';
  }

  @override
  String get compareChanged => 'Gewijzigd';

  @override
  String get compareChangeList => 'Lijst met wijzigingen';

  @override
  String compareChangePosition(int current, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count wijzigingen',
      one: '1 wijziging',
    );
    return '$current / $_temp0';
  }

  @override
  String get compareComparing => 'Vergelijken…';

  @override
  String get compareEmptyLabel => '(leeg)';

  @override
  String compareFailedPage(int page) {
    return 'Pagina $page kon niet worden vergeleken';
  }

  @override
  String get compareLineUp => 'Bladen uitlijnen';

  @override
  String get compareMoveLeft => 'Naar links';

  @override
  String get compareMoveRight => 'Naar rechts';

  @override
  String get compareNextChange => 'Volgende wijziging';

  @override
  String get compareNoChanges => 'Geen wijzigingen';

  @override
  String get compareNoDifferences =>
      'Geen verschillen tussen de twee documenten';

  @override
  String get compareOverlay => 'Overlay';

  @override
  String comparePageAdded(int page) {
    return 'Pagina $page toegevoegd';
  }

  @override
  String comparePageHeader(int page) {
    return 'Pagina $page';
  }

  @override
  String comparePageOnlyBefore(int page) {
    return 'Pagina $page staat alleen in het document ‘Voor’';
  }

  @override
  String comparePageRemoved(int page) {
    return 'Pagina $page verwijderd';
  }

  @override
  String comparePickNew(int number) {
    return 'Punt $number van 2: tik op dezelfde hoek in ‘Na’';
  }

  @override
  String comparePickOld(int number) {
    return 'Punt $number van 2: tik op een duidelijke hoek in ‘Voor’';
  }

  @override
  String get comparePickPoints => 'Twee punten kiezen';

  @override
  String get comparePointsDoNotFit =>
      'Met die punten lijnen de bladen niet uit. Kies op beide bladen dezelfde twee plekken, ver uit elkaar.';

  @override
  String get comparePreviousChange => 'Vorige wijziging';

  @override
  String get compareRemoved => 'Verwijderd';

  @override
  String get compareSideBySide => 'Naast elkaar';

  @override
  String get compareSwap => 'Voor en na omwisselen';

  @override
  String get compareUnchanged => 'Ongewijzigd';

  @override
  String get copy => 'Kopiëren';

  @override
  String get cut => 'Knippen';

  @override
  String get delete => 'Verwijderen';

  @override
  String get done => 'Klaar';

  @override
  String get edit => 'Bewerken';

  @override
  String get editorViewAuthorNameTitle => 'Auteursnaam';

  @override
  String get lineStyleDashDot => 'Streep-punt';

  @override
  String get lineStyleDashed => 'Gestreept';

  @override
  String get lineStyleDotted => 'Gestippeld';

  @override
  String get lineStyleSolid => 'Doorlopend';

  @override
  String get measCalibrate => 'Kalibreren';

  @override
  String get measCalibrateScale => 'Schaal kalibreren';

  @override
  String get measDepthLabel => 'Diepte: ';

  @override
  String get measKindAngle => 'Hoek';

  @override
  String get measKindArc => 'Boog';

  @override
  String get measKindArea => 'Oppervlakte';

  @override
  String get measKindCount => 'Aantal';

  @override
  String get measKindLength => 'Lengte';

  @override
  String get measKindNetArea => 'Netto-oppervlakte';

  @override
  String get measKindPerimeter => 'Omtrek';

  @override
  String get measKindSlope => 'Helling';

  @override
  String get measKindVolume => 'Volume';

  @override
  String get measLineRepresents => 'De lijn die u tekende vertegenwoordigt:';

  @override
  String get measMeasure => 'Meten';

  @override
  String get measThisPage => 'Deze pagina';

  @override
  String get measAllUnscaled => 'Alle pagina’s zonder schaal';

  @override
  String get measSetScale => 'Meetschaal instellen';

  @override
  String get measSetScaleButton => 'Schaal instellen';

  @override
  String get measVolumeDepth => 'Volumediepte';

  @override
  String get measCustomValueTitle => 'Meetwaarde';

  @override
  String get menuAddNode => 'Knooppunt toevoegen';

  @override
  String get menuEditMeasurementValue => 'Meetwaarde bewerken';

  @override
  String get menuAddLeader => 'Verwijslijn toevoegen';

  @override
  String menuApplyAnnotationsToPagesTitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Annotaties op pagina\'s toepassen',
      one: 'Annotatie op pagina\'s toepassen',
    );
    return '$_temp0';
  }

  @override
  String get menuApplyToPages => 'Toepassen op pagina\'s…';

  @override
  String get propLeader => 'Verwijslijn';

  @override
  String get propOutlineWidth => 'Omtrekdikte';

  @override
  String get menuRotateSelection => 'Rond het selectiemidden draaien…';

  @override
  String get menuRotateEach => 'Elke annotatie draaien…';

  @override
  String get rotationAngleTitle => 'Rotatie (graden, tegen de klok in)';

  @override
  String get menuGroup => 'Groeperen';

  @override
  String get menuUngroup => 'Groepering opheffen';

  @override
  String get menuBringToFront => 'Naar voorgrond';

  @override
  String get menuCheck => 'Aanvinken';

  @override
  String get menuChooseValue => 'Waarde kiezen…';

  @override
  String get menuClearCheck => 'Vinkje wissen';

  @override
  String get menuConvertToCheckBox => 'Omzetten naar selectievakje';

  @override
  String get menuConvertToImageButton => 'Omzetten naar afbeeldingsknop';

  @override
  String get menuConvertToTextField => 'Omzetten naar tekstveld';

  @override
  String get menuDeleteField => 'Veld verwijderen';

  @override
  String get menuEditValue => 'Waarde bewerken…';

  @override
  String get menuFieldName => 'Veldnaam';

  @override
  String get menuFieldValue => 'Veldwaarde';

  @override
  String get menuFlattenForm => 'Formulier afvlakken';

  @override
  String get menuLock => 'Vergrendelen';

  @override
  String get menuUnlock => 'Ontgrendelen';

  @override
  String get menuRecolour => 'Herkleuren…';

  @override
  String get menuSaveAsImage => 'Opslaan als afbeelding…';

  @override
  String get menuRemoveNode => 'Knooppunt verwijderen';

  @override
  String get menuRemoveLeader => 'Verwijslijn verwijderen';

  @override
  String get menuAddNoteHere => 'Notitie hier toevoegen';

  @override
  String get menuEditLink => 'Link bewerken…';

  @override
  String get menuRemoveLink => 'Link verwijderen';

  @override
  String get linkEditDialogTitle => 'Link bewerken';

  @override
  String get menuSaveToStamps => 'Opslaan bij stempels';

  @override
  String get menuSetAsDefaultStyle => 'Als standaardstijl instellen';

  @override
  String get menuRename => 'Naam wijzigen…';

  @override
  String get menuSelectOption => 'Optie selecteren';

  @override
  String get menuSendToBack => 'Naar achtergrond';

  @override
  String get menuSetImage => 'Afbeelding instellen…';

  @override
  String get menuTextStyle => 'Tekststijl…';

  @override
  String get none => 'Geen';

  @override
  String get ok => 'OK';

  @override
  String get overlayColor => 'Kleur';

  @override
  String get overlayEditText => 'Tekst bewerken';

  @override
  String get overlayFont => 'Lettertype';

  @override
  String get overlayLarger => 'Groter';

  @override
  String get overlayMore => 'Meer';

  @override
  String get overlayNote => 'Notitie';

  @override
  String get overlaySmaller => 'Kleiner';

  @override
  String get overlayStampText => 'Stempeltekst';

  @override
  String get linkDialogTitle => 'Link toevoegen';

  @override
  String get linkKindWeb => 'Webadres';

  @override
  String get linkKindPage => 'Pagina in document';

  @override
  String get linkUrlLabel => 'URL';

  @override
  String get linkPageLabel => 'Paginanummer';

  @override
  String get toolLink => 'Link';

  @override
  String get overlayUnderline => 'Onderstrepen';

  @override
  String pageRangeErrorBounds(int count) {
    return 'Voer pagina\'s in tussen 1 en $count.';
  }

  @override
  String get pageRangeErrorOrder =>
      'De laatste pagina mag niet vóór de eerste liggen.';

  @override
  String get pageRangeFrom => 'Van';

  @override
  String pageRangePageCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count pagina\'s',
      one: '1 pagina',
    );
    return '$_temp0';
  }

  @override
  String get pageRangeTo => 'Tot';

  @override
  String get panelDragToMovePanel => 'Sleep om paneel te verplaatsen';

  @override
  String get paste => 'Plakken';

  @override
  String get propAlign => 'Uitlijnen';

  @override
  String get propAlignCenter => 'Centreren';

  @override
  String get propAlignLeft => 'Links uitlijnen';

  @override
  String get propAlignRight => 'Rechts uitlijnen';

  @override
  String propAnnotationCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count annotaties',
      one: '$count annotatie',
    );
    return '$_temp0';
  }

  @override
  String get propAuthor => 'Auteur';

  @override
  String get propAutoSize => 'Automatisch aanpassen';

  @override
  String get propBold => 'Vet';

  @override
  String get propBoldLetter => 'B';

  @override
  String get propBundledFont => 'Meegeleverd lettertype';

  @override
  String get propCallout => 'Bijschrift';

  @override
  String get propCharSpacing => 'Tekenafstand';

  @override
  String get propColor => 'Kleur';

  @override
  String get propColour => 'Kleur';

  @override
  String get propContents => 'Inhoud';

  @override
  String get propCornerRadius => 'Hoekradius';

  @override
  String get propEditsApplyToAll =>
      'Bewerkingen gelden voor alle compatibele annotaties';

  @override
  String get propFieldName => 'Veldnaam';

  @override
  String get propFieldTypeCheckBox => 'Selectievakje';

  @override
  String get propFieldTypeComboBox => 'Vervolgkeuzelijst';

  @override
  String get propFieldTypeImageButton => 'Afbeeldingsknop';

  @override
  String get propFieldTypeListBox => 'Keuzelijst';

  @override
  String get propFieldTypeRadioGroup => 'Keuzerondjesgroep';

  @override
  String get propFieldTypeSignature => 'Handtekening';

  @override
  String get propFieldTypeText => 'Tekstveld';

  @override
  String propFieldTypeTooltip(String type) {
    return 'Veldtype: $type';
  }

  @override
  String get propFieldTypeUnknown => 'Onbekend veld';

  @override
  String get propFill => 'Vulling';

  @override
  String get propFont => 'Lettertype';

  @override
  String get propFontSubsetTooltip =>
      'Dit lettertype is een subset - alleen de tekens die al in het document worden gebruikt, kunnen worden getypt.';

  @override
  String get propFontWidth => 'Letterbreedte';

  @override
  String get propGeometryHeight => 'H';

  @override
  String get propGeometryWidth => 'B';

  @override
  String get propGeometryX => 'X';

  @override
  String get propGeometryY => 'Y';

  @override
  String get propItalic => 'Cursief';

  @override
  String get propItalicLetter => 'I';

  @override
  String get propLimitedCharacters => 'Beperkte tekens';

  @override
  String get propLineEnd => 'Lijneinde';

  @override
  String get propLineEndingButt => 'Plat';

  @override
  String get propLineEndingCircle => 'Cirkel';

  @override
  String get propLineEndingClosedArrow => 'Gesloten pijl';

  @override
  String get propLineEndingClosedArrowRev => 'Gesloten pijl (omg.)';

  @override
  String get propLineEndingDiamond => 'Ruit';

  @override
  String get propLineEndingOpenArrow => 'Open pijl';

  @override
  String get propLineEndingOpenArrowRev => 'Open pijl (omg.)';

  @override
  String get propLineEndingSlash => 'Schuine streep';

  @override
  String get propLineEndingSquare => 'Vierkant';

  @override
  String get propLineSpacing => 'Regelafstand';

  @override
  String get propLineStart => 'Lijnbegin';

  @override
  String get propLineType => 'Lijntype';

  @override
  String get propRegion => 'Gemarkeerd gebied';

  @override
  String get propRegionPolygon => 'Veelhoek';

  @override
  String get propRegionCloud => 'Wolk';

  @override
  String get propLoadFont => 'Lettertype laden…';

  @override
  String get propLoadFontSubtitle => 'TTF- of OTF-bestand';

  @override
  String get propMoreColors => 'Meer kleuren…';

  @override
  String get propMultiline => 'Meerdere regels';

  @override
  String get propNoFill => 'Geen vulling';

  @override
  String get propNoFontsFound => 'Geen lettertypen gevonden';

  @override
  String get propNoOutline => 'Geen omtrek';

  @override
  String get propOpacity => 'Dekking';

  @override
  String get propOutline => 'Omtrek';

  @override
  String get propPageLabel => 'Pagina';

  @override
  String propPageNumber(int number) {
    return 'Pagina $number';
  }

  @override
  String get propPropertiesTitle => 'Eigenschappen';

  @override
  String get propRecentlyUsed => 'Onlangs gebruikt';

  @override
  String get propScale => 'Schaal';

  @override
  String get propSearchFonts => 'Lettertypen zoeken';

  @override
  String get propSectionAllFonts => 'Alle lettertypen';

  @override
  String get propSectionAppearance => 'Weergave';

  @override
  String get propSectionContent => 'Inhoud';

  @override
  String get propSectionComments => 'Opmerkingen';

  @override
  String get propSectionFormField => 'Formulierveld';

  @override
  String get propSectionInThisDocument => 'In dit document';

  @override
  String get propSectionPositionSize => 'Positie & grootte (pt)';

  @override
  String get propSectionSelection => 'Selectie';

  @override
  String get propSectionText => 'Tekst';

  @override
  String get propSelectAnnotationPrompt =>
      'Selecteer een annotatie om de eigenschappen te zien';

  @override
  String get propSize => 'Grootte';

  @override
  String get propStandardPdfFont => 'Standaard-PDF-lettertype';

  @override
  String get propStroke => 'Lijn';

  @override
  String get propStyle => 'Stijl';

  @override
  String get propSystemFont => 'Systeemlettertype';

  @override
  String get propType => 'Type';

  @override
  String get propUnderline => 'Onderstrepen';

  @override
  String get propVaries => 'Verschilt';

  @override
  String get redo => 'Opnieuw';

  @override
  String get reflowNoContent => 'Geen extraheerbare inhoud';

  @override
  String reflowPageLabel(int number) {
    return 'Pagina $number';
  }

  @override
  String get reflowSaveOrShare => 'Opslaan of delen';

  @override
  String get reflowViewFigure => 'Afbeelding weergeven';

  @override
  String get remove => 'Verwijderen';

  @override
  String get rename => 'Naam wijzigen';

  @override
  String get reset => 'Herstellen';

  @override
  String get save => 'Opslaan';

  @override
  String get sbarActionJavaScript => 'JavaScript';

  @override
  String sbarActionPage(int page) {
    return 'Pagina $page';
  }

  @override
  String get sbarCallout => 'Bijschrift';

  @override
  String get sbarFieldButton => 'Knopveld';

  @override
  String get sbarFieldChoice => 'Keuzeveld';

  @override
  String get sbarFieldGeneric => 'Formulierveld';

  @override
  String get sbarFieldSignature => 'Handtekeningveld';

  @override
  String get sbarFieldText => 'Tekstveld';

  @override
  String get sbarStateAccepted => 'Geaccepteerd';

  @override
  String get sbarStateCancelled => 'Geannuleerd';

  @override
  String get sbarStateMarked => 'Gemarkeerd';

  @override
  String get sbarStateRejected => 'Afgewezen';

  @override
  String get sbarStateResolved => 'Opgelost';

  @override
  String get sbarStateUnmarked => 'Niet gemarkeerd';

  @override
  String get searchAnnotations => 'Annotaties doorzoeken';

  @override
  String get searchClearSearch => 'Zoekopdracht wissen';

  @override
  String get searchEmptyHint =>
      'Doorzoek het document om hier alle overeenkomsten te zien';

  @override
  String get searchMatchCase => 'Hoofdlettergevoelig';

  @override
  String searchMatchCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count overeenkomsten',
      one: '1 overeenkomst',
    );
    return '$_temp0';
  }

  @override
  String get searchNextMatch => 'Volgende overeenkomst';

  @override
  String searchNoMatches(String query) {
    return 'Geen overeenkomsten voor “$query”';
  }

  @override
  String searchPageHeader(int page) {
    return 'Pagina $page';
  }

  @override
  String get searchPreviousMatch => 'Vorige overeenkomst';

  @override
  String get searchRegex => 'Reguliere expressie';

  @override
  String get searchReplace => 'Vervangen';

  @override
  String get searchReplaceAll => 'Alles vervangen';

  @override
  String get searchReplaceHint => 'Vervangen door';

  @override
  String get searchReplaceNotTargetable =>
      'Die overeenkomst kan niet afzonderlijk worden vervangen — gebruik Alles vervangen of bewerk hem met het inhoudsgereedschap';

  @override
  String searchReplaced(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count overeenkomsten vervangen',
      one: '1 overeenkomst vervangen',
      zero: 'Niets vervangen',
    );
    return '$_temp0';
  }

  @override
  String get searchRedact => 'Markeren voor redactie';

  @override
  String get searchRedactMark => 'Markeren';

  @override
  String get searchRedactMarkAll => 'Alles markeren';

  @override
  String get searchRedactHint =>
      'Markeringen blijven controleerbaar tot je de redacties toepast';

  @override
  String searchRedactMarked(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count overeenkomsten gemarkeerd voor redactie',
      one: '1 overeenkomst gemarkeerd voor redactie',
      zero: 'Al gemarkeerd',
    );
    return '$_temp0';
  }

  @override
  String get searchResultsTitle => 'Zoekresultaten';

  @override
  String get searchWholeWord => 'Heel woord';

  @override
  String get shellControls => 'Bediening';

  @override
  String get shellDefaultAuthor => 'Standaardauteur…';

  @override
  String get formXfaUnsupportedNotice =>
      'Dit formulier gebruikt XFA, dat hier niet kan worden ingevuld, dus de velden worden niet getoond. Open het in een app die XFA-formulieren ondersteunt om het in te vullen.';

  @override
  String get shellHighlightFormFields => 'Formuliervelden markeren';

  @override
  String get shellKeyboardShortcutsMenu => 'Sneltoetsen…';

  @override
  String get shellKeyboardShortcutsTitle => 'Sneltoetsen';

  @override
  String get shellShortcutsSearchHint => 'Sneltoetsen zoeken';

  @override
  String shellShortcutsNoMatches(String query) {
    return 'Geen sneltoetsen komen overeen met “$query”';
  }

  @override
  String get shellShortcutGroupSelect => 'Selecteren';

  @override
  String get shellShortcutGroupMarkup => 'Opmaak';

  @override
  String get shellShortcutGroupDraw => 'Tekenen';

  @override
  String get shellShortcutGroupShapes => 'Vormen';

  @override
  String get shellShortcutGroupInsert => 'Invoegen';

  @override
  String get shellShortcutGroupMeasure => 'Meten';

  @override
  String get shellShortcutGroupEdit => 'Bewerken';

  @override
  String get shellNotSet => 'Niet ingesteld';

  @override
  String get shellPageColor => 'Paginakleur…';

  @override
  String get shellPageGrid => 'Paginaraster';

  @override
  String get shellViewPages => 'Pagina\'s';

  @override
  String get shellPanelAnnotations => 'Annotaties';

  @override
  String get shellPanelBookmarks => 'Bladwijzers';

  @override
  String get shellPanelPages => 'Pagina\'s';

  @override
  String get shellPanelProperties => 'Eigenschappen';

  @override
  String get shellPanelSearchResults => 'Zoekresultaten';

  @override
  String get shellPanels => 'Panelen';

  @override
  String get shellPressAKey => 'Druk op een toets';

  @override
  String get shellPressLetterKeyHint =>
      'Druk op een lettertoets of Delete om te wissen.';

  @override
  String get shellReflow => 'Herschikken';

  @override
  String get shellReflowText => 'Tekst herschikken';

  @override
  String get shellResetZoom => 'Zoom herstellen';

  @override
  String get shellSectionShell => 'Shell';

  @override
  String get shellSectionView => 'Weergave';

  @override
  String get shellSettings => 'Instellingen';

  @override
  String get shellShowAnnotations => 'Annotaties tonen';

  @override
  String get shellShowScrollbarChapters =>
      'Hoofdstukken op de schuifbalk tonen';

  @override
  String get shellTwoPageView => 'Weergave van twee pagina\'s';

  @override
  String get shellTwoPageCover => 'Voorpagina apart tonen';

  @override
  String get shellTabHere => 'Tabblad hier';

  @override
  String get shellUnbound => 'Niet toegewezen';

  @override
  String get shellZoom => 'Zoom';

  @override
  String sidebarByAuthor(String author) {
    return 'door $author';
  }

  @override
  String get sidebarCancelSelection => 'Selectie annuleren';

  @override
  String get sidebarClearSearch => 'Zoekopdracht wissen';

  @override
  String get sidebarFilter => 'Annotaties filteren';

  @override
  String get sidebarFilterType => 'Type';

  @override
  String get sidebarFilterAuthor => 'Auteur';

  @override
  String get sidebarFilterClear => 'Filters wissen';

  @override
  String get sidebarDeleteSelected => 'Geselecteerde verwijderen';

  @override
  String get sidebarDeleteSignature => 'Handtekening verwijderen';

  @override
  String get sidebarLockAnnotation => 'Vergrendelen';

  @override
  String get sidebarUnlockAnnotation => 'Ontgrendelen';

  @override
  String get sidebarMore => 'Meer';

  @override
  String get sidebarNoAnnotations => 'Geen annotaties';

  @override
  String get sidebarNoMatchingAnnotations => 'Geen overeenkomende annotaties';

  @override
  String sidebarPageHeader(int number) {
    return 'Pagina $number';
  }

  @override
  String get sidebarRemoveSignatureBody =>
      'Hiermee wordt de digitale handtekening uit het document verwijderd. U kunt dit ongedaan maken.';

  @override
  String sidebarRemoveSignatureBodyNamed(String name) {
    return 'Hiermee wordt de digitale handtekening van \"$name\" uit het document verwijderd. U kunt dit ongedaan maken.';
  }

  @override
  String get sidebarRemoveSignatureTitle => 'Handtekening verwijderen?';

  @override
  String get sidebarReopen => 'Opnieuw openen';

  @override
  String get sidebarReply => 'Beantwoorden';

  @override
  String get sidebarResolve => 'Oplossen';

  @override
  String get sidebarSearchHint => 'Annotaties zoeken';

  @override
  String sidebarSelectedCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count geselecteerd',
      one: '$count geselecteerd',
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
  String get sidebarWriteReplyHint => 'Schrijf een antwoord…';

  @override
  String get markupsTitle => 'Markeringenlijst';

  @override
  String get markupsSearchHint => 'Markeringen zoeken';

  @override
  String get markupsEmpty => 'Nog geen markeringen';

  @override
  String get markupsNoMatches => 'Geen overeenkomende markeringen';

  @override
  String markupsCount(int shown, int total) {
    return '$shown van $total';
  }

  @override
  String get markupsReading => 'Markeringen lezen…';

  @override
  String get markupsSubject => 'Onderwerp';

  @override
  String get markupsPageLabel => 'Paginalabel';

  @override
  String get markupsComment => 'Opmerking';

  @override
  String get markupsStatus => 'Status';

  @override
  String get markupsMeasurement => 'Meting';

  @override
  String get markupsReplies => 'Antwoorden';

  @override
  String get markupsLocked => 'Vergrendeld';

  @override
  String get markupsCreated => 'Gemaakt';

  @override
  String get markupsModified => 'Gewijzigd';

  @override
  String get markupsValue => 'Waarde';

  @override
  String get markupsUnit => 'Eenheid';

  @override
  String get markupsCurrentPage => 'Huidige pagina';

  @override
  String get markupsSort => 'Sorteren';

  @override
  String get markupsSortAscending => 'Oplopend';

  @override
  String get markupsSortDescending => 'Aflopend';

  @override
  String get markupsSetStatus => 'Status instellen';

  @override
  String get markupsExport => 'CSV exporteren';

  @override
  String markupsExportShown(int count) {
    return 'Getoonde markeringen ($count)';
  }

  @override
  String markupsExportAll(int count) {
    return 'Alle markeringen ($count)';
  }

  @override
  String get sigTitle => 'Handtekening';

  @override
  String get sigUseTrackpad => 'Trackpad gebruiken';

  @override
  String get sigTrackpadHint =>
      'Teken met één vinger op je trackpad. Druk op een willekeurige toets als je klaar bent.';

  @override
  String get signIdCreate => 'Aanmaken';

  @override
  String get signIdEmail => 'E-mail (optioneel)';

  @override
  String get signIdName => 'Naam';

  @override
  String get signIdNameHint =>
      'Uw naam, zoals die op de handtekening moet verschijnen';

  @override
  String get signIdNameRequired => 'Voer een naam in';

  @override
  String get signIdOrganization => 'Organisatie (optioneel)';

  @override
  String get signIdSelfSignedInfo =>
      'Hiermee maakt u een zelfondertekende identiteit. Handtekeningen worden weergegeven als \"ondertekend, geldigheid onbekend\" in Adobe Acrobat en andere lezers - hetzelfde als hun eigen zelfondertekende ID\'s. Het groene vinkje vereist een betaalde, openbaar vertrouwde CA.';

  @override
  String get signIdTitle => 'Ondertekeningsidentiteit aanmaken';

  @override
  String get stampBox => 'Vak';

  @override
  String get stampCircle => 'Cirkel';

  @override
  String get stampCustomCaption => 'Aangepaste stempel';

  @override
  String get stampDateFormat => 'Datumnotatie';

  @override
  String get stampDeleteComponent => 'Geselecteerd onderdeel verwijderen';

  @override
  String get stampDeleteStamp => 'Stempel verwijderen';

  @override
  String get stampEditStamp => 'Stempel bewerken';

  @override
  String get stampExport => 'Exporteren…';

  @override
  String get stampFieldDate => 'Datum';

  @override
  String get stampFieldDateTime => 'Datum & tijd';

  @override
  String get stampFieldTime => 'Tijd';

  @override
  String get stampFieldUsername => 'Gebruikersnaam';

  @override
  String get stampFont => 'Lettertype';

  @override
  String get stampFontBold => 'Vet';

  @override
  String get stampFontItalic => 'Cursief';

  @override
  String get stampHeight => 'Hoogte';

  @override
  String get stampImage => 'Afbeelding';

  @override
  String get stampImport => 'Importeren…';

  @override
  String get stampInsertField => 'Veld invoegen';

  @override
  String get stampMoreColors => 'Meer kleuren…';

  @override
  String get stampNewStamp => 'Nieuwe stempel…';

  @override
  String get stampNewStampTitle => 'Nieuwe stempel';

  @override
  String get stampSavedToCollection => 'Opgeslagen bij stempels';

  @override
  String get stampSelectTextToEdit => 'Selecteer tekst om te bewerken';

  @override
  String get stampSelectedText => 'Geselecteerde tekst';

  @override
  String get stampSignature => 'Handtekening';

  @override
  String get stampStamps => 'Stempels';

  @override
  String get stampText => 'Tekst';

  @override
  String get stampTime12Hour => '12 uur';

  @override
  String get stampTime24Hour => '24 uur';

  @override
  String get stampTimeFormat => 'Tijdnotatie';

  @override
  String get stampWidth => 'Breedte';

  @override
  String get takeoffArea => 'Oppervlakte';

  @override
  String get takeoffCount => 'Aantal';

  @override
  String get takeoffEmpty => 'Nog geen metingen.';

  @override
  String takeoffGroupCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count groepen',
      one: '$count groep',
    );
    return '$_temp0';
  }

  @override
  String takeoffItemCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count items',
      one: '$count item',
    );
    return '$_temp0';
  }

  @override
  String get takeoffLength => 'Lengte';

  @override
  String get takeoffTitle => 'Hoeveelheden';

  @override
  String get tbAddInkAnnotation => 'Inktannotatie toevoegen';

  @override
  String get tbAlign => 'Uitlijnen';

  @override
  String get tbAlignBottom => 'Onder uitlijnen';

  @override
  String get tbAlignHorizontalCenters => 'Horizontale middens uitlijnen';

  @override
  String get tbAlignLeft => 'Links uitlijnen';

  @override
  String get tbAlignRight => 'Rechts uitlijnen';

  @override
  String get tbAlignTop => 'Boven uitlijnen';

  @override
  String get tbAlignVerticalCenters => 'Verticale middens uitlijnen';

  @override
  String get tbAnnotationsFlattened => 'Annotaties in de pagina\'s afgevlakt';

  @override
  String get tbApplyRedactionsMessage =>
      'De gemarkeerde inhoud wordt permanent uit het document verwijderd. Dit kan niet ongedaan worden gemaakt.';

  @override
  String get tbApplyRedactionsTitle => 'Redacties toepassen?';

  @override
  String get tbApplyRedactionsTooltip => 'Redacties toepassen (onomkeerbaar)';

  @override
  String get tbFindToRedact => 'Tekst zoeken om te redigeren';

  @override
  String get tbAutosizeTextBox => 'Tekstvak automatisch aanpassen (Alt+Z)';

  @override
  String get tbAutosizeTextFont => 'Lettertype passend maken in tekstvak';

  @override
  String get tbCalibrateScaleHint =>
      'Teken een lijn met bekende lengte om de schaal te kalibreren.';

  @override
  String get tbCharSpacing => 'Tekenafstand';

  @override
  String get tbCheckBoxOption => 'Selectievakje';

  @override
  String get tbCheckMarksOnDocument => 'Vinkjes op het document';

  @override
  String get tbCropImage => 'Afbeelding bijsnijden';

  @override
  String get tbCroppingImage => 'Bezig met bijsnijden';

  @override
  String get tbCropApply => 'Bijsnijden toepassen';

  @override
  String get tbCropCancel => 'Bijsnijden annuleren';

  @override
  String get tbCropReset => 'Bijsnijden herstellen';

  @override
  String get tbColorLabel => 'Kleur';

  @override
  String get tbColorProcessingTooltip =>
      'Kleurverwerking - pagina-inhoudkleuren zoeken en vervangen';

  @override
  String tbColorsReplaced(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count kleuren vervangen',
      one: '1 kleur vervangen',
      zero: 'Geen overeenkomende kleuren gevonden',
    );
    return '$_temp0';
  }

  @override
  String get tbConvertToCheckBox => 'Omzetten naar selectievakje';

  @override
  String get tbConvertToImageButton => 'Omzetten naar afbeeldingsknop';

  @override
  String get tbConvertToTextField => 'Omzetten naar tekstveld';

  @override
  String get tbCornerRadius => 'Hoekradius';

  @override
  String tbDeleteAnnotations(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count annotaties verwijderen',
      one: 'Annotatie verwijderen',
    );
    return '$_temp0';
  }

  @override
  String get tbDeleteElement => 'Element verwijderen';

  @override
  String get tbDeleteField => 'Veld verwijderen';

  @override
  String get tbDiscardDrawing => 'Tekening verwijderen';

  @override
  String get tbDistributeHorizontally => 'Horizontaal verdelen';

  @override
  String get tbDistributeVertically => 'Verticaal verdelen';

  @override
  String get tbDrawNewSignature => 'Nieuwe handtekening tekenen…';

  @override
  String get tbEditAnnotationText => 'Annotatietekst bewerken';

  @override
  String get tbEditTextStyle => 'Tekst & stijl bewerken';

  @override
  String get tbElement => 'Element';

  @override
  String get tbEraserSize => 'Gumgrootte';

  @override
  String get tbFieldActions => 'Veldacties';

  @override
  String get tbFieldName => 'Veldnaam';

  @override
  String tbFieldNamed(String name) {
    return 'Veld: $name';
  }

  @override
  String get tbFieldValue => 'Veldwaarde';

  @override
  String get tbFill => 'Vulling';

  @override
  String get tbFingerDraws =>
      'Vinger tekent - tik zodat deze in plaats daarvan scrolt';

  @override
  String get tbFingerScrolls =>
      'Vinger scrolt (pen tekent) - tik zodat deze tekent';

  @override
  String get tbFlattenAnnotationsTooltip =>
      'Annotaties in de pagina\'s afvlakken';

  @override
  String get tbFlattenForm => 'Formulier afvlakken';

  @override
  String get tbFlattenFormBakeValues =>
      'Formulier afvlakken - waarden in de pagina\'s vastleggen';

  @override
  String get tbFlattenLabel => 'Afvlakken';

  @override
  String get tbFont => 'Lettertype';

  @override
  String get tbFontSize => 'Tekengrootte';

  @override
  String get tbFontWidth => 'Letterbreedte';

  @override
  String get tbFormFieldsFlattened =>
      'Formuliervelden in de pagina\'s afgevlakt';

  @override
  String get tbGroupDraw => 'Tekenen';

  @override
  String get tbGroupEdit => 'Bewerken';

  @override
  String get tbGroupInsert => 'Invoegen';

  @override
  String get tbGroupMarkup => 'Opmaak';

  @override
  String get tbGroupMeasure => 'Meten';

  @override
  String get tbGroupSelect => 'Selecteren';

  @override
  String get tbGroupShapes => 'Vormen';

  @override
  String get tbImageButtonOption => 'Afbeeldingsknop';

  @override
  String get tbLineEnd => 'Lijneinde';

  @override
  String get tbLineSpacing => 'Regelafstand';

  @override
  String get tbLineStart => 'Lijnbegin';

  @override
  String get tbLineType => 'Lijntype';

  @override
  String get tbManageStamps => 'Stempels beheren…';

  @override
  String get tbMarkupHighlight => 'Markeren';

  @override
  String get tbMarkupHighlightTip => 'Selectie markeren';

  @override
  String get tbMarkupSquiggly => 'Golvend onderstrepen';

  @override
  String get tbMarkupSquigglyTip => 'Selectie golvend onderstrepen';

  @override
  String get tbMarkupStrikeOut => 'Doorhalen';

  @override
  String get tbMarkupStrikeOutTip => 'Selectie doorhalen';

  @override
  String get tbMarkupUnderline => 'Onderstrepen';

  @override
  String get tbMarkupUnderlineTip => 'Selectie onderstrepen';

  @override
  String get tbMoreColors => 'Meer kleuren…';

  @override
  String get tbNameArrow => 'Pijl';

  @override
  String get tbNameCallout => 'Bijschrift';

  @override
  String get tbNameCloudCallout => 'Wolkbijschrift';

  @override
  String get tbNameCloudPolygon => 'Wolkveelhoek';

  @override
  String get tbNameCount => 'Aantal';

  @override
  String get tbNameDigitalSignature => 'Digitale handtekening';

  @override
  String get tbNameDraw => 'Tekenen';

  @override
  String get tbNameEllipse => 'Ellips';

  @override
  String get tbNameEraser => 'Inktstreken wissen';

  @override
  String get tbNameHand => 'Hand';

  @override
  String get tbNameHighlight => 'Markeren';

  @override
  String get tbNameImage => 'Afbeelding';

  @override
  String get tbNameLine => 'Lijn';

  @override
  String get tbNameMeasureAngle => 'Hoek meten';

  @override
  String get tbNameMeasureArc => 'Booglengte meten';

  @override
  String get tbNameMeasureCustom => 'Aangepaste maat (waarde typen)';

  @override
  String get tbNameMeasureArea => 'Oppervlakte meten';

  @override
  String get tbNameMeasureDistance => 'Afstand meten';

  @override
  String get tbNameMeasurePerimeter => 'Omtrek meten';

  @override
  String get tbNameMeasureSlope => 'Helling meten (stijging/loop)';

  @override
  String get tbNameMeasureVolume => 'Volume meten (oppervlakte × diepte)';

  @override
  String get tbNameNote => 'Notitie';

  @override
  String get tbNamePolygon => 'Veelhoek';

  @override
  String get tbNamePolyline => 'Polylijn';

  @override
  String get tbNameRectangle => 'Rechthoek';

  @override
  String get tbNameSelect => 'Selecteren';

  @override
  String get tbNameSignature => 'Handtekening';

  @override
  String get tbNameStamp => 'Stempel';

  @override
  String get tbNameTextBox => 'Tekstvak';

  @override
  String get tbNewFieldType =>
      'Nieuw veldtype - sleep op een pagina om er een toe te voegen';

  @override
  String get tbNoAnnotationsToFlatten => 'Geen annotaties om af te vlakken';

  @override
  String get tbNoCustomStamps => 'Geen aangepaste stempels';

  @override
  String get tbNoFormFieldsToFlatten => 'Geen formuliervelden om af te vlakken';

  @override
  String get tbNoRedactionsToApply => 'Geen redacties om toe te passen';

  @override
  String get tbNoteTitle => 'Notitie';

  @override
  String get tbOpacity => 'Dekking';

  @override
  String get tbOutline => 'Omtrek';

  @override
  String get tbPatternScale => 'Patroonschaal';

  @override
  String get tbPickColorFromPage => 'Een kleur van de pagina kiezen';

  @override
  String get tbRedactAsImages =>
      'Geredigeerde pagina\'s vervangen door afbeeldingen';

  @override
  String get tbRedactAsImagesDetail =>
      'Het veiligst: van elke geredigeerde pagina blijft alleen een afbeelding over. Tekst op die pagina\'s kan daarna niet meer worden geselecteerd of doorzocht, en het bestand wordt groter.';

  @override
  String get tbRedactionsApplied => 'Redacties toegepast';

  @override
  String get tbRedoShortcut => 'Opnieuw (⇧⌘Z)';

  @override
  String get tbReflowFailed =>
      'Kan niet herschikken - dit is geen enkelkoloms alinea die deze tool opnieuw kan afbreken. Probeer in plaats daarvan Tekst vervangen.';

  @override
  String get tbConvertToFreeText => 'Omzetten naar tekstvak';

  @override
  String get tbReflowParagraph => 'Alinea herschikken';

  @override
  String get tbRenameField => 'Veldnaam wijzigen';

  @override
  String get tbRenameFieldEllipsis => 'Veldnaam wijzigen…';

  @override
  String get tbReplaceImage => 'Afbeelding vervangen';

  @override
  String get tbReplaceImageFailed => 'Kan afbeelding niet vervangen';

  @override
  String get tbReplaceText => 'Tekst vervangen';

  @override
  String get tbSaveImage => 'Afbeelding opslaan';

  @override
  String get tbSaveShortcut => 'Opslaan… (⌘S / Ctrl+S)';

  @override
  String get tbScale => 'Schaal';

  @override
  String get tbSelectTextForMarkup => 'Selecteer tekst om opmaak te gebruiken';

  @override
  String tbSelectionCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count geselecteerd',
      one: 'Selectie',
    );
    return '$_temp0';
  }

  @override
  String get tbSetEllipsis => 'Instellen…';

  @override
  String get tbStamp => 'Stempel';

  @override
  String get tbStampText => 'Stempeltekst';

  @override
  String get tbStrokeOpacityFont => 'Lijn, dekking, lettertype';

  @override
  String get tbStrokeWidthLabel => 'Lijndikte';

  @override
  String tbStrokeWidthPreset(String width) {
    return 'Lijn $width';
  }

  @override
  String get tbStyle => 'Stijl';

  @override
  String get tbTakeoffTotals => 'Hoeveelheidstotalen';

  @override
  String get tbTextBorder => 'Tekstrand';

  @override
  String get tbTextColour => 'Tekstkleur';

  @override
  String get tbTextFieldOption => 'Tekstveld';

  @override
  String get tbTextFill => 'Tekstvulling';

  @override
  String get tbTextStyleEllipsis => 'Tekststijl…';

  @override
  String get tbTextTitle => 'Tekst';

  @override
  String get tbTipCallout =>
      'Bijschrift - sleep van het punt naar waar het vak komt';

  @override
  String get tbTipCloudCallout =>
      'Wolkbijschrift - sleep een wolk om het gebied en typ dan de notitie';

  @override
  String get tbTipContent => 'Pagina-inhoud bewerken';

  @override
  String get tbTipCount => 'Aantal - tik om vinkjes te plaatsen en te tellen';

  @override
  String get tbTipDigitalSignature =>
      'Digitale handtekening - sleep een vak om te plaatsen en te ondertekenen';

  @override
  String get tbTipForm =>
      'Formuliervelden - tik om te selecteren, dubbeltik om in te vullen, sleep om toe te voegen';

  @override
  String get tbTipHighlightDraw => 'Markeren - teken uit de vrije hand';

  @override
  String get tbTipImage => 'Afbeelding - tik om te plaatsen of sleep een vak';

  @override
  String get tbTipMeasureAngle => 'Hoek meten - klik drie punten';

  @override
  String get tbTipMeasureArc => 'Booglengte meten - klik drie punten';

  @override
  String get tbTipRedact => 'Redigeren - sleep een gebied en pas toe';

  @override
  String get tbTipSignature =>
      'Handtekening - tik op een pagina om te plaatsen';

  @override
  String get tbTipSnapshot =>
      'Momentopname - sleep een gebied om het vast te leggen (plak terug als vector)';

  @override
  String get tbToolContent => 'Inhoud';

  @override
  String get tbToolForm => 'Formulier';

  @override
  String get tbToolRedact => 'Redigeren';

  @override
  String get tbToolSnapshot => 'Momentopname';

  @override
  String get tbTools => 'Gereedschappen';

  @override
  String get tbTotals => 'Totalen';

  @override
  String get tbTypeTextEachTime => 'Elke keer tekst typen';

  @override
  String get tbUnderline => 'Onderstrepen';

  @override
  String get tbUndoShortcut => 'Ongedaan maken (⌘Z)';

  @override
  String get textStyleFont => 'Lettertype';

  @override
  String get textStyleFontSize => 'Tekengrootte';

  @override
  String get textStyleKeep => 'behouden';

  @override
  String get textStyleStyle => 'Stijl';

  @override
  String get textStyleText => 'Tekst';

  @override
  String get textStyleTextFill => 'Tekstvulling';

  @override
  String get textStyleTitle => 'Tekst & stijl bewerken';

  @override
  String get thumbAddPage => 'Pagina toevoegen';

  @override
  String get thumbClearSelection => 'Selectie wissen';

  @override
  String thumbCopyPages(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count pagina\'s kopiëren',
      one: 'Pagina kopiëren',
    );
    return '$_temp0';
  }

  @override
  String get thumbCopySelectedPages => 'Geselecteerde pagina\'s kopiëren';

  @override
  String thumbCutPages(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count pagina\'s knippen',
      one: 'Pagina knippen',
    );
    return '$_temp0';
  }

  @override
  String get thumbCutSelectedPages => 'Geselecteerde pagina\'s knippen';

  @override
  String thumbDeletePages(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count pagina\'s verwijderen',
      one: 'Pagina verwijderen',
    );
    return '$_temp0';
  }

  @override
  String get thumbDeleteSelectedPages => 'Geselecteerde pagina\'s verwijderen';

  @override
  String thumbDuplicatePages(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count pagina\'s dupliceren',
      one: 'Pagina dupliceren',
    );
    return '$_temp0';
  }

  @override
  String get thumbExportPagesEllipsis => 'Pagina\'s exporteren…';

  @override
  String thumbExportPagesMenu(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count pagina\'s exporteren…',
      one: 'Pagina exporteren…',
    );
    return '$_temp0';
  }

  @override
  String get thumbExportSelectedPages => 'Geselecteerde pagina\'s exporteren';

  @override
  String get thumbInsertBlankAfter => 'Lege pagina hierna invoegen';

  @override
  String get thumbInsertBlankBefore => 'Lege pagina hiervoor invoegen';

  @override
  String get thumbInsertFileFailed => 'Kan dat bestand niet invoegen.';

  @override
  String get thumbInsertPdf => 'PDF invoegen…';

  @override
  String get thumbPageActions => 'Pagina-acties';

  @override
  String thumbPageNumber(int number) {
    return 'Pagina $number';
  }

  @override
  String get thumbPages => 'Pagina\'s';

  @override
  String thumbPastePages(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count pagina\'s plakken',
      one: 'Pagina plakken',
    );
    return '$_temp0';
  }

  @override
  String get thumbRotate180 => '180° draaien';

  @override
  String get thumbRotateLeft => 'Linksom draaien';

  @override
  String get thumbRotatePageRight => 'Pagina rechtsom draaien';

  @override
  String get thumbRotateRight => 'Rechtsom draaien';

  @override
  String get thumbRotateSelectedLeft =>
      'Geselecteerde pagina\'s linksom draaien';

  @override
  String get thumbRotateSelectedRight =>
      'Geselecteerde pagina\'s rechtsom draaien';

  @override
  String thumbSelectedCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count geselecteerd',
      one: '$count geselecteerd',
    );
    return '$_temp0';
  }

  @override
  String get undo => 'Ongedaan maken';

  @override
  String get viewerEditFontUnsafe =>
      'Dit PDF-lettertype of deze codering kan niet veilig worden bewerkt.';

  @override
  String get viewerEditNeedsSinglePage =>
      'Bewerken vereist een selectie op één pagina.';

  @override
  String get viewerEditNotEditableRun =>
      'Deze selectie is geen enkele bewerkbare pagina-inhoudtekstrun.';

  @override
  String get viewerEditStyleUnchangeable =>
      'Dit PDF-lettertype kan opnieuw worden getypt, maar de stijl kan niet worden gewijzigd.';

  @override
  String get viewerEditTextStyle => 'Tekst & stijl bewerken';

  @override
  String get viewerMarkup => 'Opmaak';

  @override
  String get viewerMarkupHighlight => 'Markeren';

  @override
  String get viewerMarkupSquiggly => 'Golvend';

  @override
  String get viewerMarkupStrikeOut => 'Doorhalen';

  @override
  String get viewerMarkupUnderline => 'Onderstrepen';

  @override
  String get viewerSelectAll => 'Alles selecteren';

  @override
  String get annotationLibraryTitle => 'Annotatiebibliotheek';

  @override
  String get annotationLibraryEmpty => 'Geen opgeslagen annotaties.';

  @override
  String get annotationLibraryHelp =>
      'Selecteer een ondersteunde annotatie en kies ‘Opslaan in annotatiebibliotheek’ in het menu. Koppelingen en formuliervelden kunnen niet worden opgeslagen.';

  @override
  String get annotationLibrarySave => 'Opslaan in annotatiebibliotheek';

  @override
  String get annotationLibrarySaveTitle => 'Annotatie opslaan';

  @override
  String get annotationLibraryRenameTitle => 'Bibliotheekitem hernoemen';

  @override
  String get annotationLibrarySearchHint => 'Bibliotheek doorzoeken';

  @override
  String get annotationLibraryNoMatches => 'Geen overeenkomende annotaties.';

  @override
  String get annotationLibraryUngrouped => 'Niet gegroepeerd';

  @override
  String get annotationLibraryChooseGroup => 'Naar groep verplaatsen';

  @override
  String get annotationLibraryNewGroup => 'Nieuwe groep…';

  @override
  String get annotationLibraryGroupTitle => 'Nieuwe annotatiegroep';

  @override
  String get annotationLibraryRenameGroupTitle => 'Annotatiegroep hernoemen';

  @override
  String get annotationLibraryRemoveGroup => 'Groep verwijderen';

  @override
  String get annotationLibraryPlacementHint =>
      'Klik op de pagina om te plaatsen. Druk op Escape om te annuleren.';

  @override
  String get annotationLibraryCustomStamps => 'Aangepaste stempels…';

  @override
  String get signatureLibraryManage => 'Handtekeningen beheren';

  @override
  String get signatureLibraryRenameTitle => 'Handtekening hernoemen';

  @override
  String get signatureLibraryEmpty => 'Geen opgeslagen handtekeningen.';

  @override
  String get splitTitle => 'PDF splitsen…';

  @override
  String get splitHelp =>
      'Voer paginabereiken in, gescheiden door komma’s. Elk bereik wordt een afzonderlijke PDF.';

  @override
  String get splitRanges => 'Paginabereiken';

  @override
  String splitInvalidRanges(int count) {
    return 'Gebruik pagina’s 1–$count, gescheiden door komma’s. Bereiken moeten oplopend zijn.';
  }

  @override
  String get splitConfirm => 'Splitsen';

  @override
  String get splitFailed => 'Deze PDF kon niet worden gesplitst.';

  @override
  String get guidesSnapHint =>
      'Randen en middelpunten van annotaties uitlijnen • Houd Alt ingedrukt om over te slaan';

  @override
  String get tbToolContentDelete => 'Wissen';

  @override
  String get tbTipContentDelete =>
      'Inhoud verwijderen: sleep een rechthoek of klik op de hoekpunten van een veelhoek en dubbelklik om af te ronden';

  @override
  String get menuConvertToRadioGroup => 'Omzetten naar keuzerondjesgroep';

  @override
  String get menuConvertToComboBox => 'Omzetten naar keuzelijst met invoervak';

  @override
  String get menuConvertToListBox => 'Omzetten naar keuzelijst';

  @override
  String get menuConvertToSignatureField => 'Omzetten naar handtekeningveld';

  @override
  String get menuEditOptions => 'Opties bewerken…';

  @override
  String get menuAddRadioButton => 'Knop aan groep toevoegen';

  @override
  String get formOptionsTitle => 'Veldopties';

  @override
  String get formOptionsExportValue => 'Exportwaarde';

  @override
  String get formOptionsDisplayText => 'Weergavetekst';

  @override
  String get formOptionsAllowCustomText => 'Eigen tekst toestaan';

  @override
  String get formOptionsMultiSelect => 'Meerdere selecties toestaan';

  @override
  String get searchFieldHint => 'Zoeken';

  @override
  String progressiveOpenFailed(String error) {
    return 'Kan document niet openen: $error';
  }

  @override
  String get pageRangeExportTitle => 'Pagina\'s exporteren';

  @override
  String get pageRangeExportConfirm => 'Exporteren';

  @override
  String get textStyleKeepFont => 'Behouden';

  @override
  String get guidesDialogTitle => 'Hulplijnen, uitlijnen en linialen';

  @override
  String get guidesSmartAlignment => 'Slimme uitlijningshulplijnen';

  @override
  String get guidesPageRulers => 'Paginalinialen';

  @override
  String get guidesPageRulersHint =>
      'Maten in punten tonen langs de paginaranden';

  @override
  String get guidesVerticalCursorLine => 'Verticale cursorlijn';

  @override
  String get guidesHorizontalCursorLine => 'Horizontale cursorlijn';

  @override
  String get guidesSnapToGrid => 'Uitlijnen op raster';

  @override
  String get guidesSnapToGridHint =>
      'Houd Alt ingedrukt om uitlijnen over te slaan';

  @override
  String get guidesShowGrid => 'Rasterlijnen tonen';

  @override
  String get guidesShowGridHint =>
      'Alleen weergave; wordt niet aan de PDF toegevoegd';

  @override
  String get guidesGridSpacing => 'Rasterafstand';

  @override
  String guidesGridSpacingValue(String value) {
    return '$value pt';
  }

  @override
  String get shellCursorGuidesAndGrid => 'Cursorhulplijnen en raster';

  @override
  String get commandSaveAs => 'Opslaan als…';

  @override
  String get dialogDismiss => 'Sluiten';

  @override
  String get insertPagesTitle => 'Pagina\'s invoegen';

  @override
  String get insertPagesFiles => 'Bestanden';

  @override
  String get insertPagesAddFiles => 'Bestanden toevoegen…';

  @override
  String get insertPagesSortByName => 'Sorteren op naam';

  @override
  String get insertPagesNoFiles =>
      'Voeg een of meer pdf\'s toe om in te voegen.';

  @override
  String insertPagesOpenFailed(String names) {
    return 'Kan $names niet openen. Het bestand is mogelijk beschadigd of met een wachtwoord beveiligd.';
  }

  @override
  String insertPagesFilePageCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count pagina\'s',
      one: '1 pagina',
    );
    return '$_temp0';
  }

  @override
  String get insertPagesMoveUp => 'Omhoog';

  @override
  String get insertPagesMoveDown => 'Omlaag';

  @override
  String get insertPagesRemoveFile => 'Uit lijst verwijderen';

  @override
  String get insertPagesRange => 'Pagina\'s';

  @override
  String get insertPagesRangeHint => 'Alle (bijv. 1-3, 7)';

  @override
  String insertPagesRangeInvalid(int count) {
    return 'Gebruik pagina\'s 1–$count, bijv. 1-3, 7';
  }

  @override
  String get insertPagesSubsetAll => 'Alle pagina\'s';

  @override
  String get insertPagesSubsetOdd => 'Oneven pagina\'s';

  @override
  String get insertPagesSubsetEven => 'Even pagina\'s';

  @override
  String get insertPagesReverse => 'Omgekeerde volgorde';

  @override
  String get insertPagesPlacement => 'Positie';

  @override
  String get insertPagesBefore => 'Vóór';

  @override
  String get insertPagesAfter => 'Na';

  @override
  String get insertPagesFirstPage => 'Eerste pagina';

  @override
  String get insertPagesLastPage => 'Laatste pagina';

  @override
  String get insertPagesPage => 'Pagina';

  @override
  String get insertPagesPageNumber => 'Paginanummer';

  @override
  String insertPagesOfCount(int count) {
    return 'van $count';
  }

  @override
  String insertPagesPageInvalid(int count) {
    return 'Voer 1–$count in';
  }

  @override
  String get insertPagesInterleave => 'Pagina\'s afwisselen';

  @override
  String get insertPagesInterleaveHelp =>
      'Wissel ingevoegde en bestaande pagina\'s af vanaf de positie, bijvoorbeeld om apart gescande oneven en even pagina\'s weer samen te voegen.';

  @override
  String get insertPagesRunInserted => 'Ingevoegde pagina\'s per keer';

  @override
  String get insertPagesRunExisting => 'Documentpagina\'s ertussen';

  @override
  String get insertPagesIncludeBookmarks => 'Bladwijzers meenemen';

  @override
  String get insertPagesBookmarkFiles => 'Een bladwijzer per bestand toevoegen';

  @override
  String insertPagesSummary(int inserted, int total) {
    String _temp0 = intl.Intl.pluralLogic(
      inserted,
      locale: localeName,
      other: 'Voegt $inserted pagina\'s in',
      one: 'Voegt 1 pagina in',
    );
    String _temp1 = intl.Intl.pluralLogic(
      total,
      locale: localeName,
      other: '$total pagina\'s',
      one: '1 pagina',
    );
    return '$_temp0 – het document krijgt $_temp1.';
  }

  @override
  String get insertPagesConfirm => 'Invoegen';

  @override
  String get shellBakePageColor => 'Paginakleur in bestand opslaan';

  @override
  String get pageColorNotBakedSigned =>
      'De paginakleur is niet in het bestand opgeslagen: het wijzigen van de pagina\'s zou de handtekeningen ongeldig maken.';

  @override
  String get table => 'Tabel';

  @override
  String get tableEdit => 'Tabel bewerken';

  @override
  String get tableRows => 'Rijen';

  @override
  String get tableColumns => 'Kolommen';

  @override
  String get tableStyle => 'Tabelstijl';

  @override
  String get tableStyleHint => 'Geldt voor de hele tabel.';

  @override
  String get tableBackgroundColor => 'Achtergrondkleur';

  @override
  String get tableHeaderColor => 'Kopkleur';

  @override
  String get tableTextColor => 'Tekstkleur';

  @override
  String get tableGridLines => 'Rasterlijnen';

  @override
  String get tableGridColor => 'Rasterkleur';

  @override
  String get tableGridWidth => 'Lijndikte';

  @override
  String get tableHeaderRow => 'Koprij';

  @override
  String get tableColumnWidth => 'Kolombreedte';

  @override
  String get tableRowHeight => 'Rijhoogte';

  @override
  String get tableSelectionHint =>
      'Klik op een cel om te bewerken; Shift-klik selecteert een bereik. Kopiëren en Plakken wisselen celwaarden uit met Excel.';

  @override
  String get tableClipboardError =>
      'De klembordtabel is ongeldig of bevat meer dan 500 rijen, 100 kolommen of 20.000 cellen.';

  @override
  String get duplicate => 'Dupliceren';

  @override
  String thumbResizePages(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Formaat van $count pagina\'s wijzigen…',
      one: 'Paginaformaat wijzigen…',
    );
    return '$_temp0';
  }

  @override
  String thumbFlattenPages(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count pagina\'s afvlakken',
      one: 'Pagina afvlakken',
    );
    return '$_temp0';
  }

  @override
  String pageResizeTitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Formaat van $count pagina\'s wijzigen',
      one: 'Paginaformaat wijzigen',
    );
    return '$_temp0';
  }

  @override
  String get pageResizeSize => 'Paginaformaat';

  @override
  String get pageResizeCustom => 'Aangepast';

  @override
  String get pageResizePortrait => 'Staand';

  @override
  String get pageResizeLandscape => 'Liggend';

  @override
  String get pageResizeWidth => 'Breedte';

  @override
  String get pageResizeHeight => 'Hoogte';

  @override
  String get pageResizeScaleToFit => 'Inhoud passend schalen';

  @override
  String get pageCropToContent => 'Bijsnijden tot inhoud…';

  @override
  String get pageCropScanning => 'Pagina’s controleren…';

  @override
  String get pageCropNothing =>
      'Geen lege marges gevonden die veilig kunnen worden bijgesneden.';

  @override
  String get pageCropExplanation =>
      'Hiermee worden lege marges verborgen zonder de schaal te wijzigen of inhoud te verwijderen.';

  @override
  String get pageResizeKeepSize => 'Inhoudsformaat behouden';

  @override
  String get pageResizeConfirm => 'Formaat wijzigen';

  @override
  String get pageResizeInvalid =>
      'Voer een breedte en hoogte tussen 0 en 200 inch in.';

  @override
  String get thumbArrangePages => 'Pagina’s herschikken…';

  @override
  String get pageArrangeTitle => 'Pagina’s herschikken';

  @override
  String pageArrangeSelected(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count geselecteerde pagina’s',
      one: '$count geselecteerde pagina',
    );
    return '$_temp0';
  }

  @override
  String get pageArrangeAll => 'Alle pagina’s';

  @override
  String get pageArrangeReverse => 'Volgorde omkeren';

  @override
  String get pageArrangeReverseHint => 'Laatste pagina eerst.';

  @override
  String get pageArrangeInterleave => 'Helften afwisselen';

  @override
  String get pageArrangeInterleaveHint =>
      'Wissel de eerste helft af met de tweede, één pagina per keer.';

  @override
  String get pageArrangeInterleaveReversed =>
      'Afwisselen, tweede helft omgekeerd';

  @override
  String get pageArrangeInterleaveReversedHint =>
      'Voegt een dubbelzijdige scan samen waarvan de achterkanten van achter naar voren kwamen.';

  @override
  String get pageArrangeSeparate => 'Oneven en even scheiden';

  @override
  String get pageArrangeSeparateHint =>
      'Eerst oneven posities, dan even. Maakt afwisselen ongedaan.';

  @override
  String pageArrangePreview(String pages) {
    return 'Nieuwe volgorde: $pages';
  }

  @override
  String get pageArrangeUnchanged => 'Niets te wijzigen voor deze pagina’s.';

  @override
  String get pageArrangeConfirm => 'Herschikken';

  @override
  String get tbBarGrip => 'Sleep om te koppelen of klik voor plaatsing';

  @override
  String get tbDockTop => 'Boven';

  @override
  String get tbDockBottom => 'Onder';

  @override
  String get tbDockLeft => 'Links';

  @override
  String get tbDockRight => 'Rechts';

  @override
  String get tbDockWithMainToolbar => 'Bij de hoofdwerkbalk';

  @override
  String get tbStyleInToolBars => 'In de werkbalken';

  @override
  String get tbSeparateStyleBar => 'Aparte stijlbalk';

  @override
  String get tbToolbarLayout => 'Werkbalkindeling';

  @override
  String get tbToolbarLayoutMain => 'Hoofdwerkbalk';

  @override
  String get tbToolbarLayoutStyle => 'Stijlbediening';

  @override
  String get tbToolbarLayoutStyleHint =>
      'Een stijlbalk houdt kleur, lijn, dekking en lettertype op één plek voor elk gereedschap en elke selectie.';

  @override
  String get tbToolbarLayoutToolBars => 'Werkbalken';

  @override
  String get tbToolbarLayoutToolBarsHint =>
      'Een aan een rand gekoppelde werkbalk blijft daar open. Bij de hoofdwerkbalk opent hij wanneer je zijn groep kiest.';

  @override
  String get tbToolbarLayoutReset => 'Indeling herstellen';

  @override
  String get tbToolbarMode => 'Werkbalken';

  @override
  String get tbToolbarDocked => 'Vastgezet aan de randen';

  @override
  String get tbToolbarFloating => 'Zwevend boven de pagina';

  @override
  String get tbFloatingToolbar => 'Boven de pagina laten zweven';

  @override
  String get tbPropertiesHint =>
      'Kies een gereedschap of selecteer een markering om de eigenschappen te zien';

  @override
  String get tbToolbarLayoutPropertiesHint =>
      'De eigenschappenbalk toont de acties van de selectie en de opties en stijl van het gereedschap op één plek.';

  @override
  String get tbFloatingToolbars => 'Zwevende werkbalken';

  @override
  String get tbFloatingToolbarsHint =>
      'Werkbalken boven de pagina laten zweven in plaats van ze aan de vensterranden vast te zetten';

  @override
  String get tbPackToolbars => 'Werkbalken compact plaatsen';

  @override
  String get tbPackToolbarsHint =>
      'Vult gaten in eerdere rijen zodat vastgezette werkbalken minder ruimte innemen. Werkbalken kunnen buiten volgorde verschijnen.';

  @override
  String get tbMainInHeader => 'Hoofdwerkbalk in de koptekst';

  @override
  String get tbMainInHeaderHint =>
      'Toon ongedaan maken, opnieuw, Hand en Selecteren naast zoeken als de werkbalken bovenaan vastzitten.';

  @override
  String get tbShowToolbarNames => 'Werkbalknamen tonen';

  @override
  String get tbShowToolbarNamesHint =>
      'Label elke vastgezette werkbalk (Markeren, Tekenen…) naast zijn gereedschappen. Uit bespaart ruimte; de namen blijven in de knopinfo.';

  @override
  String get tbCustomizeToolbars => 'Werkbalken aanpassen';

  @override
  String get tbCustomizeToolbarsHint =>
      'Toon grepen om werkbalken naar een andere rand te slepen of opnieuw te ordenen. Klik op Gereed als je klaar bent.';

  @override
  String get tbMoveEarlier => 'Naar voren';

  @override
  String get tbMoveLater => 'Naar achteren';
}
