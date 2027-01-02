// ignore_for_file: deprecated_member_use

// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'dart_pdf_editor_localizations.dart';

// ignore_for_file: type=lint

/// The translations for French (`fr`).
class DartPdfEditorLocalizationsFr extends DartPdfEditorLocalizations {
  DartPdfEditorLocalizationsFr([String locale = 'fr']) : super(locale);

  @override
  String get textVerticalAlign => 'Alignement vertical';

  @override
  String get textAlignTop => 'Aligner le texte en haut';

  @override
  String get textAlignMiddle => 'Centrer le texte verticalement';

  @override
  String get textAlignBottom => 'Aligner le texte en bas';

  @override
  String get add => 'Ajouter';

  @override
  String get annotCaret => 'Caret';

  @override
  String get annotCircle => 'Cercle';

  @override
  String get annotFileAttachment => 'Pièce jointe';

  @override
  String get annotFreeText => 'Zone de texte';

  @override
  String get annotHighlight => 'Surlignage';

  @override
  String get annotInk => 'Encre';

  @override
  String get annotLine => 'Ligne';

  @override
  String get annotLink => 'Lien';

  @override
  String get annotPolygon => 'Polygone';

  @override
  String get annotPolyline => 'Ligne brisée';

  @override
  String get annotRedact => 'Caviardage';

  @override
  String get annotSquare => 'Carré';

  @override
  String get annotSquiggly => 'Ondulé';

  @override
  String get annotStamp => 'Tampon';

  @override
  String get annotStrikeOut => 'Barré';

  @override
  String get annotText => 'Note';

  @override
  String get notePopupKeepOpen => 'Garder ouverte';

  @override
  String get annotUnderline => 'Souligné';

  @override
  String get annotWidget => 'Champ de formulaire';

  @override
  String get apply => 'Appliquer';

  @override
  String get bookmarkAdd => 'Ajouter un signet';

  @override
  String get bookmarkAddChild => 'Ajouter un signet enfant';

  @override
  String get bookmarkCollapse => 'Réduire';

  @override
  String get bookmarkDelete => 'Supprimer le signet';

  @override
  String get bookmarkEdit => 'Modifier le signet';

  @override
  String get bookmarkEmpty => 'Aucun signet';

  @override
  String get bookmarkExpand => 'Développer';

  @override
  String get bookmarkExpandedByDefault => 'Développé par défaut';

  @override
  String get bookmarkNoDestination => 'Aucune destination';

  @override
  String get bookmarkPageFieldLabel => 'Page';

  @override
  String bookmarkPageLabel(int number) {
    return 'Page $number';
  }

  @override
  String bookmarkPageRangeHint(int count) {
    return '1-$count';
  }

  @override
  String get bookmarkTitle => 'Signets';

  @override
  String get bookmarkTitleLabel => 'Titre';

  @override
  String get bookmarkUntitled => 'Sans titre';

  @override
  String get cancel => 'Annuler';

  @override
  String get clear => 'Effacer';

  @override
  String get close => 'Fermer';

  @override
  String get colorApplyingChanges =>
      'Application des modifications de couleur…';

  @override
  String get colorColorFormat => 'Format de couleur';

  @override
  String get colorColorTitle => 'Couleur';

  @override
  String colorColorsSelected(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count couleurs sélectionnées',
      one: '$count couleur sélectionnée',
    );
    return '$_temp0';
  }

  @override
  String get colorDocumentColors => 'Couleurs du document';

  @override
  String get colorFillColors => 'Couleurs de remplissage';

  @override
  String get colorFind => 'Rechercher';

  @override
  String get colorInDocument => 'Dans le document';

  @override
  String get colorNoColorsFound => 'Aucune couleur trouvée pour l\'instant';

  @override
  String get colorNoPageContentColors =>
      'Aucune couleur de contenu de page trouvée';

  @override
  String get colorPalette => 'Palette';

  @override
  String get colorPickColor => 'Sélectionner une couleur';

  @override
  String get colorProcessingTitle => 'Traitement des couleurs';

  @override
  String get colorRecent => 'Récentes';

  @override
  String get colorReplace => 'Remplacer';

  @override
  String get colorReplaceWithTransparent => 'Remplacer par de la transparence';

  @override
  String get colorScanning => 'Analyse…';

  @override
  String colorScanningProgress(int progress, int total) {
    return 'Analyse $progress / $total';
  }

  @override
  String colorSelectedPages(int count) {
    return 'Pages sélectionnées ($count)';
  }

  @override
  String get colorStrokeColors => 'Couleurs de trait';

  @override
  String get colorTolerance => 'Tolérance';

  @override
  String get colorTransparent => 'Transparent';

  @override
  String get colorWholeDocument => 'Document entier';

  @override
  String get compareAdded => 'Ajouté';

  @override
  String get compareAfter => 'Après';

  @override
  String get compareAlignAllPages => 'Utiliser sur toutes les pages';

  @override
  String get compareAlignAutomatic => 'Automatique';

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

    return 'Taille $scaleString %, déplacée de $distanceString mm';
  }

  @override
  String get compareAllHidden => 'Toutes les modifications sont masquées';

  @override
  String get compareBefore => 'Avant';

  @override
  String compareChangeCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count modifications',
      one: '1 modification',
    );
    return '$_temp0';
  }

  @override
  String get compareChanged => 'Modifié';

  @override
  String get compareChangeList => 'Liste des modifications';

  @override
  String compareChangePosition(int current, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count modifications',
      one: '1 modification',
    );
    return '$current / $_temp0';
  }

  @override
  String get compareComparing => 'Comparaison…';

  @override
  String get compareEmptyLabel => '(vide)';

  @override
  String compareFailedPage(int page) {
    return 'La page $page n’a pas pu être comparée';
  }

  @override
  String get compareLineUp => 'Aligner les feuilles';

  @override
  String get compareMoveLeft => 'Déplacer vers la gauche';

  @override
  String get compareMoveRight => 'Déplacer vers la droite';

  @override
  String get compareNextChange => 'Modification suivante';

  @override
  String get compareNoChanges => 'Aucune modification';

  @override
  String get compareNoDifferences =>
      'Aucune différence entre les deux documents';

  @override
  String get compareOverlay => 'Superposition';

  @override
  String comparePageAdded(int page) {
    return 'Page $page ajoutée';
  }

  @override
  String comparePageHeader(int page) {
    return 'Page $page';
  }

  @override
  String comparePageOnlyBefore(int page) {
    return 'La page $page n’existe que dans le document « Avant »';
  }

  @override
  String comparePageRemoved(int page) {
    return 'Page $page supprimée';
  }

  @override
  String comparePickNew(int number) {
    return 'Point $number sur 2 : touchez le même angle dans « Après »';
  }

  @override
  String comparePickOld(int number) {
    return 'Point $number sur 2 : touchez un angle net dans « Avant »';
  }

  @override
  String get comparePickPoints => 'Choisir deux points';

  @override
  String get comparePointsDoNotFit =>
      'Ces points n’alignent pas les feuilles. Choisissez les deux mêmes endroits sur chaque feuille, éloignés l’un de l’autre.';

  @override
  String get comparePreviousChange => 'Modification précédente';

  @override
  String get compareRemoved => 'Supprimé';

  @override
  String get compareSideBySide => 'Côte à côte';

  @override
  String get compareSwap => 'Inverser avant et après';

  @override
  String get compareUnchanged => 'Inchangé';

  @override
  String get copy => 'Copier';

  @override
  String get cut => 'Couper';

  @override
  String get delete => 'Supprimer';

  @override
  String get done => 'Terminé';

  @override
  String get edit => 'Modifier';

  @override
  String get editorViewAuthorNameTitle => 'Nom de l\'auteur';

  @override
  String get lineStyleDashDot => 'Tiret-point';

  @override
  String get lineStyleDashed => 'Tirets';

  @override
  String get lineStyleDotted => 'Pointillés';

  @override
  String get lineStyleSolid => 'Continu';

  @override
  String get measCalibrate => 'Calibrer';

  @override
  String get measCalibrateScale => 'Calibrer l\'échelle';

  @override
  String get measDepthLabel => 'Profondeur : ';

  @override
  String get measKindAngle => 'Angle';

  @override
  String get measKindArc => 'Arc';

  @override
  String get measKindArea => 'Aire';

  @override
  String get measKindCount => 'Comptage';

  @override
  String get measKindLength => 'Longueur';

  @override
  String get measKindNetArea => 'Aire nette';

  @override
  String get measKindPerimeter => 'Périmètre';

  @override
  String get measKindSlope => 'Pente';

  @override
  String get measKindVolume => 'Volume';

  @override
  String get measLineRepresents => 'La ligne que vous avez tracée représente :';

  @override
  String get measMeasure => 'Mesurer';

  @override
  String get measThisPage => 'Cette page';

  @override
  String get measAllUnscaled => 'Toutes les pages sans échelle';

  @override
  String get measSetScale => 'Définir l\'échelle de mesure';

  @override
  String get measSetScaleButton => 'Définir l\'échelle';

  @override
  String get measVolumeDepth => 'Profondeur du volume';

  @override
  String get measCustomValueTitle => 'Valeur de la mesure';

  @override
  String get menuAddNode => 'Ajouter un nœud';

  @override
  String get menuEditMeasurementValue => 'Modifier la valeur de la mesure';

  @override
  String get menuAddLeader => 'Ajouter une ligne de repère';

  @override
  String menuApplyAnnotationsToPagesTitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Appliquer les annotations aux pages',
      one: 'Appliquer l\'annotation aux pages',
    );
    return '$_temp0';
  }

  @override
  String get menuApplyToPages => 'Appliquer aux pages…';

  @override
  String get propLeader => 'Ligne de repère';

  @override
  String get propOutlineWidth => 'Épaisseur du contour';

  @override
  String get menuRotateSelection => 'Tourner autour du centre de la sélection…';

  @override
  String get menuRotateEach => 'Tourner chaque annotation…';

  @override
  String get rotationAngleTitle => 'Rotation (degrés, sens antihoraire)';

  @override
  String get menuGroup => 'Grouper';

  @override
  String get menuUngroup => 'Dissocier';

  @override
  String get menuBringToFront => 'Mettre au premier plan';

  @override
  String get menuCheck => 'Cocher';

  @override
  String get menuChooseValue => 'Choisir une valeur…';

  @override
  String get menuClearCheck => 'Décocher';

  @override
  String get menuConvertToCheckBox => 'Convertir en case à cocher';

  @override
  String get menuConvertToImageButton => 'Convertir en bouton image';

  @override
  String get menuConvertToTextField => 'Convertir en champ de texte';

  @override
  String get menuDeleteField => 'Supprimer le champ';

  @override
  String get menuEditValue => 'Modifier la valeur…';

  @override
  String get menuFieldName => 'Nom du champ';

  @override
  String get menuFieldValue => 'Valeur du champ';

  @override
  String get menuFlattenForm => 'Aplatir le formulaire';

  @override
  String get menuLock => 'Verrouiller';

  @override
  String get menuUnlock => 'Déverrouiller';

  @override
  String get menuRecolour => 'Recoloriser…';

  @override
  String get menuSaveAsImage => 'Enregistrer comme image…';

  @override
  String get menuRemoveNode => 'Supprimer le nœud';

  @override
  String get menuRemoveLeader => 'Supprimer la ligne de repère';

  @override
  String get menuAddNoteHere => 'Ajouter une note ici';

  @override
  String get menuEditLink => 'Modifier le lien…';

  @override
  String get menuRemoveLink => 'Supprimer le lien';

  @override
  String get linkEditDialogTitle => 'Modifier le lien';

  @override
  String get menuSaveToStamps => 'Enregistrer dans les tampons';

  @override
  String get menuSetAsDefaultStyle => 'Définir comme style par défaut';

  @override
  String get menuRename => 'Renommer…';

  @override
  String get menuSelectOption => 'Sélectionner l\'option';

  @override
  String get menuSendToBack => 'Mettre à l\'arrière-plan';

  @override
  String get menuSetImage => 'Définir l\'image…';

  @override
  String get menuTextStyle => 'Style de texte…';

  @override
  String get none => 'Aucun';

  @override
  String get ok => 'OK';

  @override
  String get overlayColor => 'Couleur';

  @override
  String get overlayEditText => 'Modifier le texte';

  @override
  String get overlayFont => 'Police';

  @override
  String get overlayLarger => 'Plus grand';

  @override
  String get overlayMore => 'Plus';

  @override
  String get overlayNote => 'Note';

  @override
  String get overlaySmaller => 'Plus petit';

  @override
  String get overlayStampText => 'Texte du tampon';

  @override
  String get linkDialogTitle => 'Ajouter un lien';

  @override
  String get linkKindWeb => 'Adresse web';

  @override
  String get linkKindPage => 'Page du document';

  @override
  String get linkUrlLabel => 'URL';

  @override
  String get linkPageLabel => 'Numéro de page';

  @override
  String get toolLink => 'Lien';

  @override
  String get overlayUnderline => 'Souligner';

  @override
  String pageRangeErrorBounds(int count) {
    return 'Saisissez des pages comprises entre 1 et $count.';
  }

  @override
  String get pageRangeErrorOrder =>
      'La dernière page ne doit pas précéder la première.';

  @override
  String get pageRangeFrom => 'De';

  @override
  String pageRangePageCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count pages',
      one: '1 page',
    );
    return '$_temp0';
  }

  @override
  String get pageRangeTo => 'À';

  @override
  String get panelDragToMovePanel => 'Faites glisser pour déplacer le panneau';

  @override
  String get paste => 'Coller';

  @override
  String get propAlign => 'Aligner';

  @override
  String get propAlignCenter => 'Centrer';

  @override
  String get propAlignLeft => 'Aligner à gauche';

  @override
  String get propAlignRight => 'Aligner à droite';

  @override
  String propAnnotationCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count annotations',
      one: '$count annotation',
    );
    return '$_temp0';
  }

  @override
  String get propAuthor => 'Auteur';

  @override
  String get propAutoSize => 'Taille automatique';

  @override
  String get propBold => 'Gras';

  @override
  String get propBoldLetter => 'G';

  @override
  String get propBundledFont => 'Police intégrée';

  @override
  String get propCallout => 'Légende';

  @override
  String get propCharSpacing => 'Espacement des caractères';

  @override
  String get propColor => 'Couleur';

  @override
  String get propColour => 'Couleur';

  @override
  String get propContents => 'Contenu';

  @override
  String get propCornerRadius => 'Rayon des coins';

  @override
  String get propEditsApplyToAll =>
      'Les modifications s\'appliquent à toutes les annotations compatibles';

  @override
  String get propFieldName => 'Nom du champ';

  @override
  String get propFieldTypeCheckBox => 'Case à cocher';

  @override
  String get propFieldTypeComboBox => 'Liste déroulante';

  @override
  String get propFieldTypeImageButton => 'Bouton image';

  @override
  String get propFieldTypeListBox => 'Zone de liste';

  @override
  String get propFieldTypeRadioGroup => 'Groupe de boutons radio';

  @override
  String get propFieldTypeSignature => 'Signature';

  @override
  String get propFieldTypeText => 'Champ de texte';

  @override
  String propFieldTypeTooltip(String type) {
    return 'Type de champ : $type';
  }

  @override
  String get propFieldTypeUnknown => 'Champ inconnu';

  @override
  String get propFill => 'Remplissage';

  @override
  String get propFont => 'Police';

  @override
  String get propFontSubsetTooltip =>
      'Cette police est sous-ensemble - seuls les caractères déjà utilisés dans le document peuvent être saisis.';

  @override
  String get propFontWidth => 'Largeur de police';

  @override
  String get propGeometryHeight => 'H';

  @override
  String get propGeometryWidth => 'L';

  @override
  String get propGeometryX => 'X';

  @override
  String get propGeometryY => 'Y';

  @override
  String get propItalic => 'Italique';

  @override
  String get propItalicLetter => 'I';

  @override
  String get propLimitedCharacters => 'Caractères limités';

  @override
  String get propLineEnd => 'Fin de ligne';

  @override
  String get propLineEndingButt => 'Plat';

  @override
  String get propLineEndingCircle => 'Cercle';

  @override
  String get propLineEndingClosedArrow => 'Flèche fermée';

  @override
  String get propLineEndingClosedArrowRev => 'Flèche fermée (inv.)';

  @override
  String get propLineEndingDiamond => 'Losange';

  @override
  String get propLineEndingOpenArrow => 'Flèche ouverte';

  @override
  String get propLineEndingOpenArrowRev => 'Flèche ouverte (inv.)';

  @override
  String get propLineEndingSlash => 'Barre oblique';

  @override
  String get propLineEndingSquare => 'Carré';

  @override
  String get propLineSpacing => 'Interligne';

  @override
  String get propLineStart => 'Début de ligne';

  @override
  String get propLineType => 'Type de ligne';

  @override
  String get propRegion => 'Zone marquée';

  @override
  String get propRegionPolygon => 'Polygone';

  @override
  String get propRegionCloud => 'Nuage';

  @override
  String get propLoadFont => 'Charger une police…';

  @override
  String get propLoadFontSubtitle => 'Fichier TTF ou OTF';

  @override
  String get propMoreColors => 'Plus de couleurs…';

  @override
  String get propMultiline => 'Multiligne';

  @override
  String get propNoFill => 'Sans remplissage';

  @override
  String get propNoFontsFound => 'Aucune police trouvée';

  @override
  String get propNoOutline => 'Sans contour';

  @override
  String get propOpacity => 'Opacité';

  @override
  String get propOutline => 'Contour';

  @override
  String get propPageLabel => 'Page';

  @override
  String propPageNumber(int number) {
    return 'Page $number';
  }

  @override
  String get propPropertiesTitle => 'Propriétés';

  @override
  String get propRecentlyUsed => 'Récemment utilisées';

  @override
  String get propScale => 'Échelle';

  @override
  String get propSearchFonts => 'Rechercher des polices';

  @override
  String get propSectionAllFonts => 'Toutes les polices';

  @override
  String get propSectionAppearance => 'Apparence';

  @override
  String get propSectionContent => 'Contenu';

  @override
  String get propSectionComments => 'Commentaires';

  @override
  String get propSectionFormField => 'Champ de formulaire';

  @override
  String get propSectionInThisDocument => 'Dans ce document';

  @override
  String get propSectionPositionSize => 'Position et taille (pt)';

  @override
  String get propSectionSelection => 'Sélection';

  @override
  String get propSectionText => 'Texte';

  @override
  String get propSelectAnnotationPrompt =>
      'Sélectionnez une annotation pour voir ses propriétés';

  @override
  String get propSize => 'Taille';

  @override
  String get propStandardPdfFont => 'Police PDF standard';

  @override
  String get propStroke => 'Trait';

  @override
  String get propStyle => 'Style';

  @override
  String get propSystemFont => 'Police système';

  @override
  String get propType => 'Type';

  @override
  String get propUnderline => 'Souligné';

  @override
  String get propVaries => 'Variable';

  @override
  String get redo => 'Rétablir';

  @override
  String get reflowNoContent => 'Aucun contenu extractible';

  @override
  String reflowPageLabel(int number) {
    return 'Page $number';
  }

  @override
  String get reflowSaveOrShare => 'Enregistrer ou partager';

  @override
  String get reflowViewFigure => 'Afficher la figure';

  @override
  String get remove => 'Retirer';

  @override
  String get rename => 'Renommer';

  @override
  String get reset => 'Réinitialiser';

  @override
  String get save => 'Enregistrer';

  @override
  String get sbarActionJavaScript => 'JavaScript';

  @override
  String sbarActionPage(int page) {
    return 'Page $page';
  }

  @override
  String get sbarCallout => 'Légende';

  @override
  String get sbarFieldButton => 'Champ bouton';

  @override
  String get sbarFieldChoice => 'Champ de choix';

  @override
  String get sbarFieldGeneric => 'Champ de formulaire';

  @override
  String get sbarFieldSignature => 'Champ de signature';

  @override
  String get sbarFieldText => 'Champ de texte';

  @override
  String get sbarStateAccepted => 'Accepté';

  @override
  String get sbarStateCancelled => 'Annulé';

  @override
  String get sbarStateMarked => 'Marqué';

  @override
  String get sbarStateRejected => 'Rejeté';

  @override
  String get sbarStateResolved => 'Résolu';

  @override
  String get sbarStateUnmarked => 'Non marqué';

  @override
  String get searchAnnotations => 'Rechercher dans les annotations';

  @override
  String get searchClearSearch => 'Effacer la recherche';

  @override
  String get searchEmptyHint =>
      'Recherchez dans le document pour lister ici toutes les correspondances';

  @override
  String get searchMatchCase => 'Respecter la casse';

  @override
  String searchMatchCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count correspondances',
      one: '1 correspondance',
    );
    return '$_temp0';
  }

  @override
  String get searchNextMatch => 'Correspondance suivante';

  @override
  String searchNoMatches(String query) {
    return 'Aucune correspondance pour « $query »';
  }

  @override
  String searchPageHeader(int page) {
    return 'Page $page';
  }

  @override
  String get searchPreviousMatch => 'Correspondance précédente';

  @override
  String get searchRegex => 'Expression régulière';

  @override
  String get searchReplace => 'Remplacer';

  @override
  String get searchReplaceAll => 'Tout remplacer';

  @override
  String get searchReplaceHint => 'Remplacer par';

  @override
  String get searchReplaceNotTargetable =>
      'Cette correspondance ne peut pas être remplacée seule : utilisez « Tout remplacer » ou modifiez-la avec l’outil de contenu';

  @override
  String searchReplaced(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count correspondances remplacées',
      one: '1 correspondance remplacée',
      zero: 'Rien n’a été remplacé',
    );
    return '$_temp0';
  }

  @override
  String get searchRedact => 'Marquer pour biffure';

  @override
  String get searchRedactMark => 'Marquer';

  @override
  String get searchRedactMarkAll => 'Tout marquer';

  @override
  String get searchRedactHint =>
      'Les marques restent modifiables jusqu’à l’application des biffures';

  @override
  String searchRedactMarked(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count correspondances marquées pour biffure',
      one: '1 correspondance marquée pour biffure',
      zero: 'Déjà marqué',
    );
    return '$_temp0';
  }

  @override
  String get searchResultsTitle => 'Résultats de recherche';

  @override
  String get searchWholeWord => 'Mot entier';

  @override
  String get shellControls => 'Commandes';

  @override
  String get shellDefaultAuthor => 'Auteur par défaut…';

  @override
  String get formXfaUnsupportedNotice =>
      'Ce formulaire utilise XFA, qui ne peut pas être rempli ici : ses champs n\'apparaissent donc pas. Ouvrez-le dans une application compatible avec les formulaires XFA pour le remplir.';

  @override
  String get shellHighlightFormFields => 'Surligner les champs de formulaire';

  @override
  String get shellKeyboardShortcutsMenu => 'Raccourcis clavier…';

  @override
  String get shellKeyboardShortcutsTitle => 'Raccourcis clavier';

  @override
  String get shellShortcutsSearchHint => 'Rechercher des raccourcis';

  @override
  String shellShortcutsNoMatches(String query) {
    return 'Aucun raccourci ne correspond à « $query »';
  }

  @override
  String get shellShortcutGroupSelect => 'Sélection';

  @override
  String get shellShortcutGroupMarkup => 'Marquage';

  @override
  String get shellShortcutGroupDraw => 'Dessin';

  @override
  String get shellShortcutGroupShapes => 'Formes';

  @override
  String get shellShortcutGroupInsert => 'Insertion';

  @override
  String get shellShortcutGroupMeasure => 'Mesure';

  @override
  String get shellShortcutGroupEdit => 'Édition';

  @override
  String get shellNotSet => 'Non défini';

  @override
  String get shellPageColor => 'Couleur de page…';

  @override
  String get shellPageGrid => 'Grille de pages';

  @override
  String get shellViewPages => 'Pages';

  @override
  String get shellPanelAnnotations => 'Annotations';

  @override
  String get shellPanelBookmarks => 'Signets';

  @override
  String get shellPanelPages => 'Pages';

  @override
  String get shellPanelProperties => 'Propriétés';

  @override
  String get shellPanelSearchResults => 'Résultats de recherche';

  @override
  String get shellPanels => 'Panneaux';

  @override
  String get shellPressAKey => 'Appuyez sur une touche';

  @override
  String get shellPressLetterKeyHint =>
      'Appuyez sur une lettre, ou sur Suppr pour effacer.';

  @override
  String get shellReflow => 'Redistribution';

  @override
  String get shellReflowText => 'Redistribuer le texte';

  @override
  String get shellResetZoom => 'Réinitialiser le zoom';

  @override
  String get shellSectionShell => 'Interface';

  @override
  String get shellSectionView => 'Affichage';

  @override
  String get shellSettings => 'Paramètres';

  @override
  String get shellShowAnnotations => 'Afficher les annotations';

  @override
  String get shellShowScrollbarChapters =>
      'Afficher les chapitres dans la barre de défilement';

  @override
  String get shellTwoPageView => 'Affichage deux pages';

  @override
  String get shellTwoPageCover => 'Afficher la couverture séparément';

  @override
  String get shellTabHere => 'Onglet ici';

  @override
  String get shellUnbound => 'Non attribué';

  @override
  String get shellZoom => 'Zoom';

  @override
  String sidebarByAuthor(String author) {
    return 'par $author';
  }

  @override
  String get sidebarCancelSelection => 'Annuler la sélection';

  @override
  String get sidebarClearSearch => 'Effacer la recherche';

  @override
  String get sidebarFilter => 'Filtrer les annotations';

  @override
  String get sidebarFilterType => 'Type';

  @override
  String get sidebarFilterAuthor => 'Auteur';

  @override
  String get sidebarFilterClear => 'Effacer les filtres';

  @override
  String get sidebarDeleteSelected => 'Supprimer la sélection';

  @override
  String get sidebarDeleteSignature => 'Supprimer la signature';

  @override
  String get sidebarLockAnnotation => 'Verrouiller';

  @override
  String get sidebarUnlockAnnotation => 'Déverrouiller';

  @override
  String get sidebarMore => 'Plus';

  @override
  String get sidebarNoAnnotations => 'Aucune annotation';

  @override
  String get sidebarNoMatchingAnnotations => 'Aucune annotation correspondante';

  @override
  String sidebarPageHeader(int number) {
    return 'Page $number';
  }

  @override
  String get sidebarRemoveSignatureBody =>
      'Cela supprime la signature numérique du document. Vous pouvez annuler cette action.';

  @override
  String sidebarRemoveSignatureBodyNamed(String name) {
    return 'Cela supprime du document la signature numérique de « $name ». Vous pouvez annuler cette action.';
  }

  @override
  String get sidebarRemoveSignatureTitle => 'Supprimer la signature ?';

  @override
  String get sidebarReopen => 'Rouvrir';

  @override
  String get sidebarReply => 'Répondre';

  @override
  String get sidebarResolve => 'Résoudre';

  @override
  String get sidebarSearchHint => 'Rechercher des annotations';

  @override
  String sidebarSelectedCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count sélectionnées',
      one: '$count sélectionnée',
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
  String get sidebarWriteReplyHint => 'Écrire une réponse…';

  @override
  String get markupsTitle => 'Liste des marques';

  @override
  String get markupsSearchHint => 'Rechercher des marques';

  @override
  String get markupsEmpty => 'Aucune marque pour l’instant';

  @override
  String get markupsNoMatches => 'Aucune marque correspondante';

  @override
  String markupsCount(int shown, int total) {
    return '$shown sur $total';
  }

  @override
  String get markupsReading => 'Lecture des marques…';

  @override
  String get markupsSubject => 'Objet';

  @override
  String get markupsPageLabel => 'Libellé de page';

  @override
  String get markupsComment => 'Commentaire';

  @override
  String get markupsStatus => 'Statut';

  @override
  String get markupsMeasurement => 'Mesure';

  @override
  String get markupsReplies => 'Réponses';

  @override
  String get markupsLocked => 'Verrouillée';

  @override
  String get markupsCreated => 'Création';

  @override
  String get markupsModified => 'Modification';

  @override
  String get markupsValue => 'Valeur';

  @override
  String get markupsUnit => 'Unité';

  @override
  String get markupsCurrentPage => 'Page actuelle';

  @override
  String get markupsSort => 'Trier';

  @override
  String get markupsSortAscending => 'Croissant';

  @override
  String get markupsSortDescending => 'Décroissant';

  @override
  String get markupsSetStatus => 'Définir le statut';

  @override
  String get markupsExport => 'Exporter en CSV';

  @override
  String markupsExportShown(int count) {
    return 'Marques affichées ($count)';
  }

  @override
  String markupsExportAll(int count) {
    return 'Toutes les marques ($count)';
  }

  @override
  String get sigTitle => 'Signature';

  @override
  String get sigUseTrackpad => 'Utiliser le trackpad';

  @override
  String get sigTrackpadHint =>
      'Dessinez sur le trackpad avec un doigt. Appuyez sur une touche lorsque vous avez terminé.';

  @override
  String get signIdCreate => 'Créer';

  @override
  String get signIdEmail => 'E-mail (facultatif)';

  @override
  String get signIdName => 'Nom';

  @override
  String get signIdNameHint =>
      'Votre nom, tel qu\'il doit apparaître sur la signature';

  @override
  String get signIdNameRequired => 'Saisissez un nom';

  @override
  String get signIdOrganization => 'Organisation (facultatif)';

  @override
  String get signIdSelfSignedInfo =>
      'Cela crée une identité auto-signée. Les signatures s\'afficheront comme « signé, validité inconnue » dans Adobe Acrobat et d\'autres lecteurs - comme leurs propres identités auto-signées. La coche verte nécessite une autorité de certification payante et publiquement reconnue.';

  @override
  String get signIdTitle => 'Créer une identité de signature';

  @override
  String get stampBox => 'Rectangle';

  @override
  String get stampCircle => 'Cercle';

  @override
  String get stampCustomCaption => 'Tampon personnalisé';

  @override
  String get stampDateFormat => 'Format de date';

  @override
  String get stampDeleteComponent => 'Supprimer le composant sélectionné';

  @override
  String get stampDeleteStamp => 'Supprimer le tampon';

  @override
  String get stampEditStamp => 'Modifier le tampon';

  @override
  String get stampExport => 'Exporter…';

  @override
  String get stampFieldDate => 'Date';

  @override
  String get stampFieldDateTime => 'Date et heure';

  @override
  String get stampFieldTime => 'Heure';

  @override
  String get stampFieldUsername => 'Nom d\'utilisateur';

  @override
  String get stampFont => 'Police';

  @override
  String get stampFontBold => 'Gras';

  @override
  String get stampFontItalic => 'Italique';

  @override
  String get stampHeight => 'Hauteur';

  @override
  String get stampImage => 'Image';

  @override
  String get stampImport => 'Importer…';

  @override
  String get stampInsertField => 'Insérer un champ';

  @override
  String get stampMoreColors => 'Plus de couleurs…';

  @override
  String get stampNewStamp => 'Nouveau tampon…';

  @override
  String get stampNewStampTitle => 'Nouveau tampon';

  @override
  String get stampSavedToCollection => 'Enregistré dans les tampons';

  @override
  String get stampSelectTextToEdit => 'Sélectionnez du texte à modifier';

  @override
  String get stampSelectedText => 'Texte sélectionné';

  @override
  String get stampSignature => 'Signature';

  @override
  String get stampStamps => 'Tampons';

  @override
  String get stampText => 'Texte';

  @override
  String get stampTime12Hour => '12 h';

  @override
  String get stampTime24Hour => '24 h';

  @override
  String get stampTimeFormat => 'Format d\'heure';

  @override
  String get stampWidth => 'Largeur';

  @override
  String get takeoffArea => 'Aire';

  @override
  String get takeoffCount => 'Comptage';

  @override
  String get takeoffEmpty => 'Aucune mesure pour l\'instant.';

  @override
  String takeoffGroupCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count groupes',
      one: '$count groupe',
    );
    return '$_temp0';
  }

  @override
  String takeoffItemCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count éléments',
      one: '$count élément',
    );
    return '$_temp0';
  }

  @override
  String get takeoffLength => 'Longueur';

  @override
  String get takeoffTitle => 'Métré';

  @override
  String get tbAddInkAnnotation => 'Ajouter l\'annotation à l\'encre';

  @override
  String get tbAlign => 'Aligner';

  @override
  String get tbAlignBottom => 'Aligner en bas';

  @override
  String get tbAlignHorizontalCenters => 'Aligner les centres horizontaux';

  @override
  String get tbAlignLeft => 'Aligner à gauche';

  @override
  String get tbAlignRight => 'Aligner à droite';

  @override
  String get tbAlignTop => 'Aligner en haut';

  @override
  String get tbAlignVerticalCenters => 'Aligner les centres verticaux';

  @override
  String get tbAnnotationsFlattened => 'Annotations aplaties dans les pages';

  @override
  String get tbApplyRedactionsMessage =>
      'Le contenu marqué sera définitivement supprimé du document. Cette action est irréversible.';

  @override
  String get tbApplyRedactionsTitle => 'Appliquer les caviardages ?';

  @override
  String get tbApplyRedactionsTooltip =>
      'Appliquer les caviardages (irréversible)';

  @override
  String get tbFindToRedact => 'Rechercher du texte à biffer';

  @override
  String get tbAutosizeTextBox =>
      'Ajuster automatiquement la zone de texte (Alt+Z)';

  @override
  String get tbAutosizeTextFont => 'Adapter la police à la zone de texte';

  @override
  String get tbCalibrateScaleHint =>
      'Tracez une ligne de longueur connue pour calibrer l\'échelle.';

  @override
  String get tbCharSpacing => 'Espacement des caractères';

  @override
  String get tbCheckBoxOption => 'Case à cocher';

  @override
  String get tbCheckMarksOnDocument => 'Coches sur le document';

  @override
  String get tbCropImage => 'Rogner l\'image';

  @override
  String get tbCroppingImage => 'Rognage de l\'image';

  @override
  String get tbCropApply => 'Appliquer le rognage';

  @override
  String get tbCropCancel => 'Annuler le rognage';

  @override
  String get tbCropReset => 'Réinitialiser le rognage';

  @override
  String get tbColorLabel => 'Couleur';

  @override
  String get tbColorProcessingTooltip =>
      'Traitement des couleurs - rechercher et remplacer les couleurs du contenu de page';

  @override
  String tbColorsReplaced(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count couleurs remplacées',
      one: '1 couleur remplacée',
      zero: 'Aucune couleur correspondante trouvée',
    );
    return '$_temp0';
  }

  @override
  String get tbConvertToCheckBox => 'Convertir en case à cocher';

  @override
  String get tbConvertToImageButton => 'Convertir en bouton image';

  @override
  String get tbConvertToTextField => 'Convertir en champ de texte';

  @override
  String get tbCornerRadius => 'Rayon des coins';

  @override
  String tbDeleteAnnotations(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Supprimer $count annotations',
      one: 'Supprimer l\'annotation',
    );
    return '$_temp0';
  }

  @override
  String get tbDeleteElement => 'Supprimer l\'élément';

  @override
  String get tbDeleteField => 'Supprimer le champ';

  @override
  String get tbDiscardDrawing => 'Abandonner le dessin';

  @override
  String get tbDistributeHorizontally => 'Répartir horizontalement';

  @override
  String get tbDistributeVertically => 'Répartir verticalement';

  @override
  String get tbDrawNewSignature => 'Dessiner une nouvelle signature…';

  @override
  String get tbEditAnnotationText => 'Modifier le texte de l\'annotation';

  @override
  String get tbEditTextStyle => 'Modifier le texte et le style';

  @override
  String get tbElement => 'Élément';

  @override
  String get tbEraserSize => 'Taille de la gomme';

  @override
  String get tbFieldActions => 'Actions du champ';

  @override
  String get tbFieldName => 'Nom du champ';

  @override
  String tbFieldNamed(String name) {
    return 'Champ : $name';
  }

  @override
  String get tbFieldValue => 'Valeur du champ';

  @override
  String get tbFill => 'Remplissage';

  @override
  String get tbFingerDraws =>
      'Le doigt dessine - appuyez pour qu\'il fasse défiler à la place';

  @override
  String get tbFingerScrolls =>
      'Le doigt fait défiler (le stylet dessine) - appuyez pour qu\'il dessine';

  @override
  String get tbFlattenAnnotationsTooltip =>
      'Aplatir les annotations dans les pages';

  @override
  String get tbFlattenForm => 'Aplatir le formulaire';

  @override
  String get tbFlattenFormBakeValues =>
      'Aplatir le formulaire - fixer les valeurs dans les pages';

  @override
  String get tbFlattenLabel => 'Aplatir';

  @override
  String get tbFont => 'Police';

  @override
  String get tbFontSize => 'Taille de police';

  @override
  String get tbFontWidth => 'Largeur de police';

  @override
  String get tbFormFieldsFlattened =>
      'Champs de formulaire aplatis dans les pages';

  @override
  String get tbGroupDraw => 'Dessin';

  @override
  String get tbGroupEdit => 'Édition';

  @override
  String get tbGroupInsert => 'Insertion';

  @override
  String get tbGroupMarkup => 'Marquage';

  @override
  String get tbGroupMeasure => 'Mesure';

  @override
  String get tbGroupSelect => 'Sélection';

  @override
  String get tbGroupShapes => 'Formes';

  @override
  String get tbImageButtonOption => 'Bouton image';

  @override
  String get tbLineEnd => 'Fin de ligne';

  @override
  String get tbLineSpacing => 'Interligne';

  @override
  String get tbLineStart => 'Début de ligne';

  @override
  String get tbLineType => 'Type de ligne';

  @override
  String get tbManageStamps => 'Gérer les tampons…';

  @override
  String get tbMarkupHighlight => 'Surligner';

  @override
  String get tbMarkupHighlightTip => 'Surligner la sélection';

  @override
  String get tbMarkupSquiggly => 'Souligner en ondulé';

  @override
  String get tbMarkupSquigglyTip => 'Souligner la sélection en ondulé';

  @override
  String get tbMarkupStrikeOut => 'Barrer';

  @override
  String get tbMarkupStrikeOutTip => 'Barrer la sélection';

  @override
  String get tbMarkupUnderline => 'Souligner';

  @override
  String get tbMarkupUnderlineTip => 'Souligner la sélection';

  @override
  String get tbMoreColors => 'Plus de couleurs…';

  @override
  String get tbNameArrow => 'Flèche';

  @override
  String get tbNameCallout => 'Légende';

  @override
  String get tbNameCloudCallout => 'Légende nuage';

  @override
  String get tbNameCloudPolygon => 'Polygone nuage';

  @override
  String get tbNameCount => 'Comptage';

  @override
  String get tbNameDigitalSignature => 'Signature numérique';

  @override
  String get tbNameDraw => 'Dessin';

  @override
  String get tbNameEllipse => 'Ellipse';

  @override
  String get tbNameEraser => 'Effacer les traits d\'encre';

  @override
  String get tbNameHand => 'Main';

  @override
  String get tbNameHighlight => 'Surlignage';

  @override
  String get tbNameImage => 'Image';

  @override
  String get tbNameLine => 'Ligne';

  @override
  String get tbNameMeasureAngle => 'Mesurer un angle';

  @override
  String get tbNameMeasureArc => 'Mesurer une longueur d\'arc';

  @override
  String get tbNameMeasureCustom => 'Mesure personnalisée (saisir la valeur)';

  @override
  String get tbNameMeasureArea => 'Mesurer une aire';

  @override
  String get tbNameMeasureDistance => 'Mesurer une distance';

  @override
  String get tbNameMeasurePerimeter => 'Mesurer un périmètre';

  @override
  String get tbNameMeasureSlope => 'Mesurer une pente (dénivelé/distance)';

  @override
  String get tbNameMeasureVolume => 'Mesurer un volume (aire × profondeur)';

  @override
  String get tbNameNote => 'Note';

  @override
  String get tbNamePolygon => 'Polygone';

  @override
  String get tbNamePolyline => 'Ligne brisée';

  @override
  String get tbNameRectangle => 'Rectangle';

  @override
  String get tbNameSelect => 'Sélectionner';

  @override
  String get tbNameSignature => 'Signature';

  @override
  String get tbNameStamp => 'Tampon';

  @override
  String get tbNameTextBox => 'Zone de texte';

  @override
  String get tbNewFieldType =>
      'Nouveau type de champ - faites glisser sur une page pour en ajouter un';

  @override
  String get tbNoAnnotationsToFlatten => 'Aucune annotation à aplatir';

  @override
  String get tbNoCustomStamps => 'Aucun tampon personnalisé';

  @override
  String get tbNoFormFieldsToFlatten => 'Aucun champ de formulaire à aplatir';

  @override
  String get tbNoRedactionsToApply => 'Aucun caviardage à appliquer';

  @override
  String get tbNoteTitle => 'Note';

  @override
  String get tbOpacity => 'Opacité';

  @override
  String get tbOutline => 'Contour';

  @override
  String get tbPatternScale => 'Échelle du motif';

  @override
  String get tbPickColorFromPage => 'Prélever une couleur sur la page';

  @override
  String get tbRedactAsImages =>
      'Remplacer les pages caviardées par des images';

  @override
  String get tbRedactAsImagesDetail =>
      'Le plus sûr : seule une image de chaque page caviardée est conservée. Le texte de ces pages ne peut plus être sélectionné ni recherché, et le fichier devient plus volumineux.';

  @override
  String get tbRedactionsApplied => 'Caviardages appliqués';

  @override
  String get tbRedoShortcut => 'Rétablir (⇧⌘Z)';

  @override
  String get tbReflowFailed =>
      'Redistribution impossible - ce n\'est pas un paragraphe à une seule colonne que cet outil peut redécouper. Essayez plutôt Remplacer le texte.';

  @override
  String get tbConvertToFreeText => 'Convertir en zone de texte';

  @override
  String get tbReflowParagraph => 'Redistribuer le paragraphe';

  @override
  String get tbRenameField => 'Renommer le champ';

  @override
  String get tbRenameFieldEllipsis => 'Renommer le champ…';

  @override
  String get tbReplaceImage => 'Remplacer l\'image';

  @override
  String get tbReplaceImageFailed => 'Impossible de remplacer l\'image';

  @override
  String get tbReplaceText => 'Remplacer le texte';

  @override
  String get tbSaveImage => 'Enregistrer l\'image';

  @override
  String get tbSaveShortcut => 'Enregistrer… (⌘S / Ctrl+S)';

  @override
  String get tbScale => 'Échelle';

  @override
  String get tbSelectTextForMarkup =>
      'Sélectionnez du texte pour utiliser le marquage';

  @override
  String tbSelectionCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count sélectionnés',
      one: 'Sélection',
    );
    return '$_temp0';
  }

  @override
  String get tbSetEllipsis => 'Définir…';

  @override
  String get tbStamp => 'Tampon';

  @override
  String get tbStampText => 'Texte du tampon';

  @override
  String get tbStrokeOpacityFont => 'Trait, opacité, police';

  @override
  String get tbStrokeWidthLabel => 'Épaisseur du trait';

  @override
  String tbStrokeWidthPreset(String width) {
    return 'Trait $width';
  }

  @override
  String get tbStyle => 'Style';

  @override
  String get tbTakeoffTotals => 'Totaux du métré';

  @override
  String get tbTextBorder => 'Bordure du texte';

  @override
  String get tbTextColour => 'Couleur du texte';

  @override
  String get tbTextFieldOption => 'Champ de texte';

  @override
  String get tbTextFill => 'Remplissage du texte';

  @override
  String get tbTextStyleEllipsis => 'Style de texte…';

  @override
  String get tbTextTitle => 'Texte';

  @override
  String get tbTipCallout =>
      'Légende - faites glisser du point vers l\'emplacement de la zone';

  @override
  String get tbTipCloudCallout =>
      'Légende nuage - faites glisser un nuage autour de la zone, puis saisissez la note';

  @override
  String get tbTipContent => 'Modifier le contenu de la page';

  @override
  String get tbTipCount =>
      'Comptage - appuyez pour placer des coches et les comptabiliser';

  @override
  String get tbTipDigitalSignature =>
      'Signature numérique - faites glisser un cadre pour la placer et signer';

  @override
  String get tbTipForm =>
      'Champs de formulaire - appuyez pour sélectionner, appuyez deux fois pour remplir, faites glisser pour ajouter';

  @override
  String get tbTipHighlightDraw => 'Surlignage - dessinez à main levée';

  @override
  String get tbTipImage =>
      'Image - appuyez pour placer, ou faites glisser un cadre';

  @override
  String get tbTipMeasureAngle => 'Mesurer un angle - cliquez sur trois points';

  @override
  String get tbTipMeasureArc =>
      'Mesurer une longueur d\'arc - cliquez sur trois points';

  @override
  String get tbTipRedact =>
      'Caviarder - faites glisser une région, puis appliquez';

  @override
  String get tbTipSignature =>
      'Signature - appuyez sur une page pour la placer';

  @override
  String get tbTipSnapshot =>
      'Capture - faites glisser une région pour la capturer (recollez-la comme vecteur)';

  @override
  String get tbToolContent => 'Contenu';

  @override
  String get tbToolForm => 'Formulaire';

  @override
  String get tbToolRedact => 'Caviarder';

  @override
  String get tbToolSnapshot => 'Capture';

  @override
  String get tbTools => 'Outils';

  @override
  String get tbTotals => 'Totaux';

  @override
  String get tbTypeTextEachTime => 'Saisir le texte à chaque fois';

  @override
  String get tbUnderline => 'Souligner';

  @override
  String get tbUndoShortcut => 'Annuler (⌘Z)';

  @override
  String get textStyleFont => 'Police';

  @override
  String get textStyleFontSize => 'Taille de police';

  @override
  String get textStyleKeep => 'conserver';

  @override
  String get textStyleStyle => 'Style';

  @override
  String get textStyleText => 'Texte';

  @override
  String get textStyleTextFill => 'Remplissage du texte';

  @override
  String get textStyleTitle => 'Modifier le texte et le style';

  @override
  String get thumbAddPage => 'Ajouter une page';

  @override
  String get thumbClearSelection => 'Effacer la sélection';

  @override
  String thumbCopyPages(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Copier $count pages',
      one: 'Copier la page',
    );
    return '$_temp0';
  }

  @override
  String get thumbCopySelectedPages => 'Copier les pages sélectionnées';

  @override
  String thumbCutPages(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Couper $count pages',
      one: 'Couper la page',
    );
    return '$_temp0';
  }

  @override
  String get thumbCutSelectedPages => 'Couper les pages sélectionnées';

  @override
  String thumbDeletePages(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Supprimer $count pages',
      one: 'Supprimer la page',
    );
    return '$_temp0';
  }

  @override
  String get thumbDeleteSelectedPages => 'Supprimer les pages sélectionnées';

  @override
  String thumbDuplicatePages(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Dupliquer $count pages',
      one: 'Dupliquer la page',
    );
    return '$_temp0';
  }

  @override
  String get thumbExportPagesEllipsis => 'Exporter les pages…';

  @override
  String thumbExportPagesMenu(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Exporter $count pages…',
      one: 'Exporter la page…',
    );
    return '$_temp0';
  }

  @override
  String get thumbExportSelectedPages => 'Exporter les pages sélectionnées';

  @override
  String get thumbInsertBlankAfter => 'Insérer une page vierge après';

  @override
  String get thumbInsertBlankBefore => 'Insérer une page vierge avant';

  @override
  String get thumbInsertFileFailed => 'Impossible d\'insérer ce fichier.';

  @override
  String get thumbInsertPdf => 'Insérer un PDF…';

  @override
  String get thumbPageActions => 'Actions de page';

  @override
  String thumbPageNumber(int number) {
    return 'Page $number';
  }

  @override
  String get thumbPages => 'Pages';

  @override
  String thumbPastePages(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Coller $count pages',
      one: 'Coller la page',
    );
    return '$_temp0';
  }

  @override
  String get thumbRotate180 => 'Pivoter de 180°';

  @override
  String get thumbRotateLeft => 'Pivoter à gauche';

  @override
  String get thumbRotatePageRight => 'Pivoter la page à droite';

  @override
  String get thumbRotateRight => 'Pivoter à droite';

  @override
  String get thumbRotateSelectedLeft =>
      'Pivoter les pages sélectionnées à gauche';

  @override
  String get thumbRotateSelectedRight =>
      'Pivoter les pages sélectionnées à droite';

  @override
  String thumbSelectedCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count sélectionnées',
      one: '$count sélectionnée',
    );
    return '$_temp0';
  }

  @override
  String get undo => 'Annuler';

  @override
  String get viewerEditFontUnsafe =>
      'Cette police ou cet encodage PDF ne peut pas être modifié en toute sécurité.';

  @override
  String get viewerEditNeedsSinglePage =>
      'La modification nécessite une sélection sur une seule page.';

  @override
  String get viewerEditNotEditableRun =>
      'Cette sélection ne correspond pas à un seul segment de texte modifiable du contenu de la page.';

  @override
  String get viewerEditStyleUnchangeable =>
      'Cette police PDF peut être ressaisie, mais son style ne peut pas être modifié.';

  @override
  String get viewerEditTextStyle => 'Modifier le texte et le style';

  @override
  String get viewerMarkup => 'Marquage';

  @override
  String get viewerMarkupHighlight => 'Surligner';

  @override
  String get viewerMarkupSquiggly => 'Ondulé';

  @override
  String get viewerMarkupStrikeOut => 'Barrer';

  @override
  String get viewerMarkupUnderline => 'Souligner';

  @override
  String get viewerSelectAll => 'Tout sélectionner';

  @override
  String get annotationLibraryTitle => 'Bibliothèque d’annotations';

  @override
  String get annotationLibraryEmpty => 'Aucune annotation enregistrée.';

  @override
  String get annotationLibraryHelp =>
      'Sélectionnez une annotation prise en charge, puis choisissez « Enregistrer dans la bibliothèque d’annotations » dans son menu. Les liens et les champs de formulaire ne peuvent pas être enregistrés.';

  @override
  String get annotationLibrarySave =>
      'Enregistrer dans la bibliothèque d’annotations';

  @override
  String get annotationLibrarySaveTitle => 'Enregistrer l’annotation';

  @override
  String get annotationLibraryRenameTitle =>
      'Renommer l’élément de la bibliothèque';

  @override
  String get annotationLibrarySearchHint => 'Rechercher dans la bibliothèque';

  @override
  String get annotationLibraryNoMatches => 'Aucune annotation correspondante.';

  @override
  String get annotationLibraryUngrouped => 'Non groupées';

  @override
  String get annotationLibraryChooseGroup => 'Déplacer vers le groupe';

  @override
  String get annotationLibraryNewGroup => 'Nouveau groupe…';

  @override
  String get annotationLibraryGroupTitle => 'Nouveau groupe d’annotations';

  @override
  String get annotationLibraryRenameGroupTitle =>
      'Renommer le groupe d’annotations';

  @override
  String get annotationLibraryRemoveGroup => 'Supprimer le groupe';

  @override
  String get annotationLibraryPlacementHint =>
      'Cliquez sur la page pour placer l’annotation. Appuyez sur Échap pour annuler.';

  @override
  String get annotationLibraryCustomStamps => 'Tampons personnalisés…';

  @override
  String get signatureLibraryManage => 'Gérer les signatures';

  @override
  String get signatureLibraryRenameTitle => 'Renommer la signature';

  @override
  String get signatureLibraryEmpty => 'Aucune signature enregistrée.';

  @override
  String get splitTitle => 'Scinder le PDF…';

  @override
  String get splitHelp =>
      'Saisissez des plages de pages séparées par des virgules. Chaque plage crée un PDF distinct.';

  @override
  String get splitRanges => 'Plages de pages';

  @override
  String splitInvalidRanges(int count) {
    return 'Utilisez les pages de 1 à $count, séparées par des virgules. Les plages doivent être croissantes.';
  }

  @override
  String get splitConfirm => 'Scinder';

  @override
  String get splitFailed => 'Impossible de scinder ce PDF.';

  @override
  String get guidesSnapHint =>
      'Aligner les bords et les centres des annotations • Maintenir Alt pour ignorer';

  @override
  String get tbToolContentDelete => 'Effacer';

  @override
  String get tbTipContentDelete =>
      'Supprimer du contenu : tracez un rectangle ou cliquez sur les sommets du polygone, puis double-cliquez pour terminer';

  @override
  String get menuConvertToRadioGroup => 'Convertir en groupe de boutons radio';

  @override
  String get menuConvertToComboBox => 'Convertir en liste déroulante';

  @override
  String get menuConvertToListBox => 'Convertir en zone de liste';

  @override
  String get menuConvertToSignatureField => 'Convertir en champ de signature';

  @override
  String get menuEditOptions => 'Modifier les options…';

  @override
  String get menuAddRadioButton => 'Ajouter un bouton au groupe';

  @override
  String get formOptionsTitle => 'Options du champ';

  @override
  String get formOptionsExportValue => 'Valeur d\'exportation';

  @override
  String get formOptionsDisplayText => 'Texte affiché';

  @override
  String get formOptionsAllowCustomText => 'Autoriser un texte personnalisé';

  @override
  String get formOptionsMultiSelect => 'Autoriser la sélection multiple';

  @override
  String get searchFieldHint => 'Rechercher';

  @override
  String progressiveOpenFailed(String error) {
    return 'Impossible d\'ouvrir le document : $error';
  }

  @override
  String get pageRangeExportTitle => 'Exporter les pages';

  @override
  String get pageRangeExportConfirm => 'Exporter';

  @override
  String get textStyleKeepFont => 'Conserver';

  @override
  String get guidesDialogTitle => 'Repères, magnétisme et règles';

  @override
  String get guidesSmartAlignment => 'Repères d\'alignement intelligents';

  @override
  String get guidesPageRulers => 'Règles de page';

  @override
  String get guidesPageRulersHint =>
      'Afficher les mesures en points sur les bords de la page';

  @override
  String get guidesVerticalCursorLine => 'Ligne verticale du curseur';

  @override
  String get guidesHorizontalCursorLine => 'Ligne horizontale du curseur';

  @override
  String get guidesSnapToGrid => 'Aligner sur la grille';

  @override
  String get guidesSnapToGridHint => 'Maintenir Alt pour ignorer le magnétisme';

  @override
  String get guidesShowGrid => 'Afficher les lignes de la grille';

  @override
  String get guidesShowGridHint => 'Affichage uniquement ; non ajouté au PDF';

  @override
  String get guidesGridSpacing => 'Espacement de la grille';

  @override
  String guidesGridSpacingValue(String value) {
    return '$value pt';
  }

  @override
  String get shellCursorGuidesAndGrid => 'Repères du curseur et grille';

  @override
  String get commandSaveAs => 'Enregistrer sous…';

  @override
  String get dialogDismiss => 'Ignorer';

  @override
  String get insertPagesTitle => 'Insérer des pages';

  @override
  String get insertPagesFiles => 'Fichiers';

  @override
  String get insertPagesAddFiles => 'Ajouter des fichiers…';

  @override
  String get insertPagesSortByName => 'Trier par nom';

  @override
  String get insertPagesNoFiles => 'Ajoutez un ou plusieurs PDF à insérer.';

  @override
  String insertPagesOpenFailed(String names) {
    return 'Impossible d\'ouvrir $names. Le fichier est peut-être endommagé ou protégé par mot de passe.';
  }

  @override
  String insertPagesFilePageCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count pages',
      one: '1 page',
    );
    return '$_temp0';
  }

  @override
  String get insertPagesMoveUp => 'Monter';

  @override
  String get insertPagesMoveDown => 'Descendre';

  @override
  String get insertPagesRemoveFile => 'Retirer de la liste';

  @override
  String get insertPagesRange => 'Pages';

  @override
  String get insertPagesRangeHint => 'Toutes (ex. 1-3, 7)';

  @override
  String insertPagesRangeInvalid(int count) {
    return 'Utilisez les pages 1–$count, ex. 1-3, 7';
  }

  @override
  String get insertPagesSubsetAll => 'Toutes les pages';

  @override
  String get insertPagesSubsetOdd => 'Pages impaires';

  @override
  String get insertPagesSubsetEven => 'Pages paires';

  @override
  String get insertPagesReverse => 'Ordre inverse';

  @override
  String get insertPagesPlacement => 'Emplacement';

  @override
  String get insertPagesBefore => 'Avant';

  @override
  String get insertPagesAfter => 'Après';

  @override
  String get insertPagesFirstPage => 'Première page';

  @override
  String get insertPagesLastPage => 'Dernière page';

  @override
  String get insertPagesPage => 'Page';

  @override
  String get insertPagesPageNumber => 'Numéro de page';

  @override
  String insertPagesOfCount(int count) {
    return 'sur $count';
  }

  @override
  String insertPagesPageInvalid(int count) {
    return 'Saisissez 1–$count';
  }

  @override
  String get insertPagesInterleave => 'Entrelacer les pages';

  @override
  String get insertPagesInterleaveHelp =>
      'Alterne pages insérées et pages existantes à partir de l\'emplacement, par exemple pour réunir des pages impaires et paires numérisées séparément.';

  @override
  String get insertPagesRunInserted => 'Pages insérées à chaque fois';

  @override
  String get insertPagesRunExisting => 'Pages du document entre deux';

  @override
  String get insertPagesIncludeBookmarks => 'Inclure les signets';

  @override
  String get insertPagesBookmarkFiles => 'Ajouter un signet par fichier';

  @override
  String insertPagesSummary(int inserted, int total) {
    String _temp0 = intl.Intl.pluralLogic(
      inserted,
      locale: localeName,
      other: 'Insère $inserted pages',
      one: 'Insère 1 page',
    );
    String _temp1 = intl.Intl.pluralLogic(
      total,
      locale: localeName,
      other: '$total pages',
      one: '1 page',
    );
    return '$_temp0 : le document comptera $_temp1.';
  }

  @override
  String get insertPagesConfirm => 'Insérer';

  @override
  String get shellBakePageColor =>
      'Enregistrer la couleur de page dans le fichier';

  @override
  String get pageColorNotBakedSigned =>
      'La couleur de page n\'a pas été enregistrée dans le fichier : modifier les pages invaliderait ses signatures.';

  @override
  String get table => 'Tableau';

  @override
  String get tableEdit => 'Modifier le tableau';

  @override
  String get tableRows => 'Lignes';

  @override
  String get tableColumns => 'Colonnes';

  @override
  String get tableStyle => 'Style du tableau';

  @override
  String get tableStyleHint => 'S’applique à tout le tableau.';

  @override
  String get tableBackgroundColor => 'Couleur de fond';

  @override
  String get tableHeaderColor => 'Couleur de l’en-tête';

  @override
  String get tableTextColor => 'Couleur de police';

  @override
  String get tableGridLines => 'Quadrillage';

  @override
  String get tableGridColor => 'Couleur du quadrillage';

  @override
  String get tableGridWidth => 'Épaisseur du quadrillage';

  @override
  String get tableHeaderRow => 'Ligne d’en-tête';

  @override
  String get tableColumnWidth => 'Largeur de colonne';

  @override
  String get tableRowHeight => 'Hauteur de ligne';

  @override
  String get tableSelectionHint =>
      'Cliquez sur une cellule pour la modifier ; Maj-clic sélectionne une plage. Copier et Coller échangent les valeurs avec Excel.';

  @override
  String get tableClipboardError =>
      'Le tableau du presse-papiers est invalide ou dépasse 500 lignes, 100 colonnes ou 20 000 cellules.';

  @override
  String get duplicate => 'Dupliquer';

  @override
  String thumbResizePages(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Redimensionner $count pages…',
      one: 'Redimensionner la page…',
    );
    return '$_temp0';
  }

  @override
  String thumbFlattenPages(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Aplatir $count pages',
      one: 'Aplatir la page',
    );
    return '$_temp0';
  }

  @override
  String pageResizeTitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Redimensionner $count pages',
      one: 'Redimensionner la page',
    );
    return '$_temp0';
  }

  @override
  String get pageResizeSize => 'Format de page';

  @override
  String get pageResizeCustom => 'Personnalisé';

  @override
  String get pageResizePortrait => 'Portrait';

  @override
  String get pageResizeLandscape => 'Paysage';

  @override
  String get pageResizeWidth => 'Largeur';

  @override
  String get pageResizeHeight => 'Hauteur';

  @override
  String get pageResizeScaleToFit => 'Mettre le contenu à l\'échelle';

  @override
  String get pageCropToContent => 'Recadrer selon le contenu…';

  @override
  String get pageCropScanning => 'Vérification des pages…';

  @override
  String get pageCropNothing =>
      'Aucune marge vide ne peut être rognée en toute sécurité.';

  @override
  String get pageCropExplanation =>
      'Le recadrage masque les marges vides sans modifier l’échelle ni supprimer le contenu.';

  @override
  String get pageResizeKeepSize => 'Conserver la taille du contenu';

  @override
  String get pageResizeConfirm => 'Redimensionner';

  @override
  String get pageResizeInvalid =>
      'Saisissez une largeur et une hauteur comprises entre 0 et 200 pouces.';

  @override
  String get thumbArrangePages => 'Réorganiser les pages…';

  @override
  String get pageArrangeTitle => 'Réorganiser les pages';

  @override
  String pageArrangeSelected(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count pages sélectionnées',
      one: '$count page sélectionnée',
    );
    return '$_temp0';
  }

  @override
  String get pageArrangeAll => 'Toutes les pages';

  @override
  String get pageArrangeReverse => 'Inverser l’ordre';

  @override
  String get pageArrangeReverseHint => 'La dernière page en premier.';

  @override
  String get pageArrangeInterleave => 'Entrelacer les moitiés';

  @override
  String get pageArrangeInterleaveHint =>
      'Alterne la première moitié avec la seconde, une page à la fois.';

  @override
  String get pageArrangeInterleaveReversed =>
      'Entrelacer, seconde moitié inversée';

  @override
  String get pageArrangeInterleaveReversedHint =>
      'Réassemble une numérisation recto verso dont les versos sont sortis de la dernière à la première.';

  @override
  String get pageArrangeSeparate => 'Séparer impaires et paires';

  @override
  String get pageArrangeSeparateHint =>
      'Positions impaires d’abord, puis paires. Annule un entrelacement.';

  @override
  String pageArrangePreview(String pages) {
    return 'Nouvel ordre : $pages';
  }

  @override
  String get pageArrangeUnchanged => 'Rien à changer pour ces pages.';

  @override
  String get pageArrangeConfirm => 'Réorganiser';

  @override
  String get tbBarGrip =>
      'Faites glisser pour ancrer ou cliquez pour choisir l’emplacement';

  @override
  String get tbDockTop => 'Haut';

  @override
  String get tbDockBottom => 'Bas';

  @override
  String get tbDockLeft => 'Gauche';

  @override
  String get tbDockRight => 'Droite';

  @override
  String get tbDockWithMainToolbar => 'Avec la barre principale';

  @override
  String get tbStyleInToolBars => 'Dans les barres d’outils';

  @override
  String get tbSeparateStyleBar => 'Barre de style séparée';

  @override
  String get tbToolbarLayout => 'Disposition des barres d’outils';

  @override
  String get tbToolbarLayoutMain => 'Barre principale';

  @override
  String get tbToolbarLayoutStyle => 'Contrôles de style';

  @override
  String get tbToolbarLayoutStyleHint =>
      'Une barre de style regroupe couleur, trait, opacité et police au même endroit pour chaque outil et sélection.';

  @override
  String get tbToolbarLayoutToolBars => 'Barres d’outils';

  @override
  String get tbToolbarLayoutToolBarsHint =>
      'Une barre ancrée à un bord y reste ouverte. Avec la barre principale, elle s’ouvre quand vous choisissez son groupe.';

  @override
  String get tbToolbarLayoutReset => 'Réinitialiser la disposition';

  @override
  String get tbToolbarMode => 'Barres d’outils';

  @override
  String get tbToolbarDocked => 'Ancrées aux bords';

  @override
  String get tbToolbarFloating => 'Flottantes sur la page';

  @override
  String get tbFloatingToolbar => 'Flotter sur la page';

  @override
  String get tbPropertiesHint =>
      'Choisissez un outil ou sélectionnez une annotation pour voir ses propriétés';

  @override
  String get tbToolbarLayoutPropertiesHint =>
      'La barre des propriétés réunit les actions de la sélection ainsi que les options et le style de l’outil.';

  @override
  String get tbFloatingToolbars => 'Barres d’outils flottantes';

  @override
  String get tbFloatingToolbarsHint =>
      'Faire flotter les barres d’outils sur la page au lieu de les ancrer aux bords de la fenêtre';

  @override
  String get tbPackToolbars => 'Compacter les barres d’outils';

  @override
  String get tbPackToolbarsHint =>
      'Remplit les espaces des rangées précédentes pour que les barres ancrées prennent moins de place. Les barres peuvent apparaître dans le désordre.';

  @override
  String get tbMainInHeader => 'Barre principale dans l’en-tête';

  @override
  String get tbMainInHeaderHint =>
      'Affiche Annuler, Rétablir, Main et Sélection à côté de la recherche quand les barres sont ancrées en haut.';

  @override
  String get tbShowToolbarNames => 'Afficher les noms des barres';

  @override
  String get tbShowToolbarNamesHint =>
      'Étiquette chaque barre ancrée (Annotation, Dessin…) à côté de ses outils. Désactivé, cela libère de la place ; les noms restent dans les info-bulles.';

  @override
  String get tbCustomizeToolbars => 'Personnaliser les barres d’outils';

  @override
  String get tbCustomizeToolbarsHint =>
      'Affiche des poignées pour déplacer les barres vers un autre bord ou les réordonner. Cliquez sur OK une fois terminé.';

  @override
  String get tbMoveEarlier => 'Déplacer avant';

  @override
  String get tbMoveLater => 'Déplacer après';
}
