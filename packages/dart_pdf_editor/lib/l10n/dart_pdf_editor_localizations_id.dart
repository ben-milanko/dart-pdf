// ignore_for_file: deprecated_member_use

// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'dart_pdf_editor_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Indonesian (`id`).
class DartPdfEditorLocalizationsId extends DartPdfEditorLocalizations {
  DartPdfEditorLocalizationsId([String locale = 'id']) : super(locale);

  @override
  String get textVerticalAlign => 'Perataan vertikal';

  @override
  String get textAlignTop => 'Ratakan teks ke atas';

  @override
  String get textAlignMiddle => 'Ratakan teks ke tengah secara vertikal';

  @override
  String get textAlignBottom => 'Ratakan teks ke bawah';

  @override
  String get add => 'Tambah';

  @override
  String get annotCaret => 'Sisipan';

  @override
  String get annotCircle => 'Lingkaran';

  @override
  String get annotFileAttachment => 'Lampiran berkas';

  @override
  String get annotFreeText => 'Kotak teks';

  @override
  String get annotHighlight => 'Sorotan';

  @override
  String get annotInk => 'Tinta';

  @override
  String get annotLine => 'Garis';

  @override
  String get annotLink => 'Tautan';

  @override
  String get annotPolygon => 'Poligon';

  @override
  String get annotPolyline => 'Garis banyak';

  @override
  String get annotRedact => 'Redaksi';

  @override
  String get annotSquare => 'Persegi';

  @override
  String get annotSquiggly => 'Bergelombang';

  @override
  String get annotStamp => 'Stempel';

  @override
  String get annotStrikeOut => 'Coret';

  @override
  String get annotText => 'Catatan';

  @override
  String get notePopupKeepOpen => 'Tetap buka';

  @override
  String get annotUnderline => 'Garis bawah';

  @override
  String get annotWidget => 'Bidang formulir';

  @override
  String get apply => 'Terapkan';

  @override
  String get bookmarkAdd => 'Tambah markah';

  @override
  String get bookmarkAddChild => 'Tambah markah anak';

  @override
  String get bookmarkCollapse => 'Ciutkan';

  @override
  String get bookmarkDelete => 'Hapus markah';

  @override
  String get bookmarkEdit => 'Edit markah';

  @override
  String get bookmarkEmpty => 'Tidak ada markah';

  @override
  String get bookmarkExpand => 'Perluas';

  @override
  String get bookmarkExpandedByDefault => 'Diperluas secara bawaan';

  @override
  String get bookmarkNoDestination => 'Tidak ada tujuan';

  @override
  String get bookmarkPageFieldLabel => 'Halaman';

  @override
  String bookmarkPageLabel(int number) {
    return 'Halaman $number';
  }

  @override
  String bookmarkPageRangeHint(int count) {
    return '1-$count';
  }

  @override
  String get bookmarkTitle => 'Markah';

  @override
  String get bookmarkTitleLabel => 'Judul';

  @override
  String get bookmarkUntitled => 'Tanpa judul';

  @override
  String get cancel => 'Batal';

  @override
  String get clear => 'Bersihkan';

  @override
  String get close => 'Tutup';

  @override
  String get colorApplyingChanges => 'Menerapkan perubahan warna…';

  @override
  String get colorColorFormat => 'Format warna';

  @override
  String get colorColorTitle => 'Warna';

  @override
  String colorColorsSelected(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count warna dipilih',
      one: '$count warna dipilih',
    );
    return '$_temp0';
  }

  @override
  String get colorDocumentColors => 'Warna dokumen';

  @override
  String get colorFillColors => 'Warna isian';

  @override
  String get colorFind => 'Cari';

  @override
  String get colorInDocument => 'Dalam dokumen';

  @override
  String get colorNoColorsFound => 'Belum ada warna yang ditemukan';

  @override
  String get colorNoPageContentColors =>
      'Tidak ada warna konten halaman yang ditemukan';

  @override
  String get colorPalette => 'Palet';

  @override
  String get colorPickColor => 'Pilih warna';

  @override
  String get colorProcessingTitle => 'Pemrosesan warna';

  @override
  String get colorRecent => 'Terkini';

  @override
  String get colorReplace => 'Ganti';

  @override
  String get colorReplaceWithTransparent => 'Ganti dengan transparan';

  @override
  String get colorScanning => 'Memindai…';

  @override
  String colorScanningProgress(int progress, int total) {
    return 'Memindai $progress / $total';
  }

  @override
  String colorSelectedPages(int count) {
    return 'Halaman terpilih ($count)';
  }

  @override
  String get colorStrokeColors => 'Warna garis';

  @override
  String get colorTolerance => 'Toleransi';

  @override
  String get colorTransparent => 'Transparan';

  @override
  String get colorWholeDocument => 'Seluruh dokumen';

  @override
  String get compareAdded => 'Ditambahkan';

  @override
  String get compareAfter => 'Sesudah';

  @override
  String get compareAlignAllPages => 'Gunakan di semua halaman';

  @override
  String get compareAlignAutomatic => 'Otomatis';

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

    return 'Ukuran $scaleString%, digeser $distanceString mm';
  }

  @override
  String get compareAllHidden => 'Semua perubahan disembunyikan';

  @override
  String get compareBefore => 'Sebelum';

  @override
  String compareChangeCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count perubahan',
      one: '1 perubahan',
    );
    return '$_temp0';
  }

  @override
  String get compareChanged => 'Diubah';

  @override
  String get compareChangeList => 'Daftar perubahan';

  @override
  String compareChangePosition(int current, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count perubahan',
      one: '1 perubahan',
    );
    return '$current / $_temp0';
  }

  @override
  String get compareComparing => 'Membandingkan…';

  @override
  String get compareEmptyLabel => '(kosong)';

  @override
  String compareFailedPage(int page) {
    return 'Halaman $page tidak dapat dibandingkan';
  }

  @override
  String get compareLineUp => 'Sejajarkan lembar';

  @override
  String get compareMoveLeft => 'Geser ke kiri';

  @override
  String get compareMoveRight => 'Geser ke kanan';

  @override
  String get compareNextChange => 'Perubahan berikutnya';

  @override
  String get compareNoChanges => 'Tidak ada perubahan';

  @override
  String get compareNoDifferences => 'Tidak ada perbedaan antara kedua dokumen';

  @override
  String get compareOverlay => 'Hamparan';

  @override
  String comparePageAdded(int page) {
    return 'Halaman $page ditambahkan';
  }

  @override
  String comparePageHeader(int page) {
    return 'Halaman $page';
  }

  @override
  String comparePageOnlyBefore(int page) {
    return 'Halaman $page hanya ada di dokumen “Sebelum”';
  }

  @override
  String comparePageRemoved(int page) {
    return 'Halaman $page dihapus';
  }

  @override
  String comparePickNew(int number) {
    return 'Titik $number dari 2: ketuk sudut yang sama di “Sesudah”';
  }

  @override
  String comparePickOld(int number) {
    return 'Titik $number dari 2: ketuk sudut yang jelas di “Sebelum”';
  }

  @override
  String get comparePickPoints => 'Pilih dua titik';

  @override
  String get comparePointsDoNotFit =>
      'Titik-titik itu tidak menyejajarkan kedua lembar. Pilih dua tempat yang sama di kedua lembar, yang berjauhan.';

  @override
  String get comparePreviousChange => 'Perubahan sebelumnya';

  @override
  String get compareRemoved => 'Dihapus';

  @override
  String get compareSideBySide => 'Berdampingan';

  @override
  String get compareSwap => 'Tukar sebelum dan sesudah';

  @override
  String get compareUnchanged => 'Tidak berubah';

  @override
  String get copy => 'Salin';

  @override
  String get cut => 'Potong';

  @override
  String get delete => 'Hapus';

  @override
  String get done => 'Selesai';

  @override
  String get edit => 'Edit';

  @override
  String get editorViewAuthorNameTitle => 'Nama penulis';

  @override
  String get lineStyleDashDot => 'Garis-titik';

  @override
  String get lineStyleDashed => 'Putus-putus';

  @override
  String get lineStyleDotted => 'Titik-titik';

  @override
  String get lineStyleSolid => 'Padat';

  @override
  String get measCalibrate => 'Kalibrasi';

  @override
  String get measCalibrateScale => 'Kalibrasi skala';

  @override
  String get measDepthLabel => 'Kedalaman: ';

  @override
  String get measKindAngle => 'Sudut';

  @override
  String get measKindArc => 'Busur';

  @override
  String get measKindArea => 'Luas';

  @override
  String get measKindCount => 'Jumlah';

  @override
  String get measKindLength => 'Panjang';

  @override
  String get measKindNetArea => 'Luas bersih';

  @override
  String get measKindPerimeter => 'Keliling';

  @override
  String get measKindSlope => 'Kemiringan';

  @override
  String get measKindVolume => 'Volume';

  @override
  String get measLineRepresents => 'Garis yang Anda gambar mewakili:';

  @override
  String get measMeasure => 'Ukur';

  @override
  String get measThisPage => 'Halaman ini';

  @override
  String get measAllUnscaled => 'Semua halaman tanpa skala';

  @override
  String get measSetScale => 'Atur skala pengukuran';

  @override
  String get measSetScaleButton => 'Atur skala';

  @override
  String get measVolumeDepth => 'Kedalaman volume';

  @override
  String get measCustomValueTitle => 'Nilai ukuran';

  @override
  String get menuAddNode => 'Tambah simpul';

  @override
  String get menuEditMeasurementValue => 'Edit nilai ukuran';

  @override
  String get menuAddLeader => 'Tambah garis penunjuk';

  @override
  String menuApplyAnnotationsToPagesTitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Terapkan anotasi ke halaman',
      one: 'Terapkan anotasi ke halaman',
    );
    return '$_temp0';
  }

  @override
  String get menuApplyToPages => 'Terapkan ke halaman…';

  @override
  String get propLeader => 'Garis penunjuk';

  @override
  String get propOutlineWidth => 'Ketebalan garis tepi';

  @override
  String get menuRotateSelection => 'Putar di sekitar pusat pilihan…';

  @override
  String get menuRotateEach => 'Putar setiap anotasi…';

  @override
  String get rotationAngleTitle =>
      'Rotasi (derajat, berlawanan arah jarum jam)';

  @override
  String get menuGroup => 'Kelompokkan';

  @override
  String get menuUngroup => 'Pisahkan kelompok';

  @override
  String get menuBringToFront => 'Bawa ke depan';

  @override
  String get menuCheck => 'Centang';

  @override
  String get menuChooseValue => 'Pilih nilai…';

  @override
  String get menuClearCheck => 'Hapus centang';

  @override
  String get menuConvertToCheckBox => 'Ubah menjadi kotak centang';

  @override
  String get menuConvertToImageButton => 'Ubah menjadi tombol gambar';

  @override
  String get menuConvertToTextField => 'Ubah menjadi bidang teks';

  @override
  String get menuDeleteField => 'Hapus bidang';

  @override
  String get menuEditValue => 'Edit nilai…';

  @override
  String get menuFieldName => 'Nama bidang';

  @override
  String get menuFieldValue => 'Nilai bidang';

  @override
  String get menuFlattenForm => 'Ratakan formulir';

  @override
  String get menuLock => 'Kunci';

  @override
  String get menuUnlock => 'Buka kunci';

  @override
  String get menuRecolour => 'Warnai ulang…';

  @override
  String get menuSaveAsImage => 'Simpan sebagai gambar…';

  @override
  String get menuRemoveNode => 'Hapus simpul';

  @override
  String get menuRemoveLeader => 'Hapus garis penunjuk';

  @override
  String get menuAddNoteHere => 'Tambahkan catatan di sini';

  @override
  String get menuEditLink => 'Edit tautan…';

  @override
  String get menuRemoveLink => 'Hapus tautan';

  @override
  String get linkEditDialogTitle => 'Edit tautan';

  @override
  String get menuSaveToStamps => 'Simpan ke stempel';

  @override
  String get menuSetAsDefaultStyle => 'Jadikan gaya bawaan';

  @override
  String get menuRename => 'Ganti nama…';

  @override
  String get menuSelectOption => 'Pilih opsi';

  @override
  String get menuSendToBack => 'Kirim ke belakang';

  @override
  String get menuSetImage => 'Atur gambar…';

  @override
  String get menuTextStyle => 'Gaya teks…';

  @override
  String get none => 'Tidak ada';

  @override
  String get ok => 'OK';

  @override
  String get overlayColor => 'Warna';

  @override
  String get overlayEditText => 'Edit teks';

  @override
  String get overlayFont => 'Font';

  @override
  String get overlayLarger => 'Lebih besar';

  @override
  String get overlayMore => 'Lainnya';

  @override
  String get overlayNote => 'Catatan';

  @override
  String get overlaySmaller => 'Lebih kecil';

  @override
  String get overlayStampText => 'Teks stempel';

  @override
  String get linkDialogTitle => 'Tambahkan tautan';

  @override
  String get linkKindWeb => 'Alamat web';

  @override
  String get linkKindPage => 'Halaman dalam dokumen';

  @override
  String get linkUrlLabel => 'URL';

  @override
  String get linkPageLabel => 'Nomor halaman';

  @override
  String get toolLink => 'Tautan';

  @override
  String get overlayUnderline => 'Garis bawah';

  @override
  String pageRangeErrorBounds(int count) {
    return 'Masukkan halaman antara 1 dan $count.';
  }

  @override
  String get pageRangeErrorOrder =>
      'Halaman terakhir tidak boleh sebelum halaman pertama.';

  @override
  String get pageRangeFrom => 'Dari';

  @override
  String pageRangePageCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count halaman',
      one: '1 halaman',
    );
    return '$_temp0';
  }

  @override
  String get pageRangeTo => 'Sampai';

  @override
  String get panelDragToMovePanel => 'Seret untuk memindahkan panel';

  @override
  String get paste => 'Tempel';

  @override
  String get propAlign => 'Rata';

  @override
  String get propAlignCenter => 'Rata tengah';

  @override
  String get propAlignLeft => 'Rata kiri';

  @override
  String get propAlignRight => 'Rata kanan';

  @override
  String propAnnotationCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count anotasi',
      one: '$count anotasi',
    );
    return '$_temp0';
  }

  @override
  String get propAuthor => 'Penulis';

  @override
  String get propAutoSize => 'Ukuran otomatis';

  @override
  String get propBold => 'Tebal';

  @override
  String get propBoldLetter => 'B';

  @override
  String get propBundledFont => 'Font bawaan';

  @override
  String get propCallout => 'Keterangan';

  @override
  String get propCharSpacing => 'Spasi karakter';

  @override
  String get propColor => 'Warna';

  @override
  String get propColour => 'Warna';

  @override
  String get propContents => 'Isi';

  @override
  String get propCornerRadius => 'Radius sudut';

  @override
  String get propEditsApplyToAll =>
      'Perubahan berlaku untuk semua anotasi yang kompatibel';

  @override
  String get propFieldName => 'Nama bidang';

  @override
  String get propFieldTypeCheckBox => 'Kotak centang';

  @override
  String get propFieldTypeComboBox => 'Kotak kombo';

  @override
  String get propFieldTypeImageButton => 'Tombol gambar';

  @override
  String get propFieldTypeListBox => 'Kotak daftar';

  @override
  String get propFieldTypeRadioGroup => 'Grup radio';

  @override
  String get propFieldTypeSignature => 'Tanda tangan';

  @override
  String get propFieldTypeText => 'Bidang teks';

  @override
  String propFieldTypeTooltip(String type) {
    return 'Tipe bidang: $type';
  }

  @override
  String get propFieldTypeUnknown => 'Bidang tak dikenal';

  @override
  String get propFill => 'Isian';

  @override
  String get propFont => 'Font';

  @override
  String get propFontSubsetTooltip =>
      'Font ini adalah subset - hanya karakter yang sudah digunakan dalam dokumen yang dapat diketik.';

  @override
  String get propFontWidth => 'Lebar font';

  @override
  String get propGeometryHeight => 'T';

  @override
  String get propGeometryWidth => 'L';

  @override
  String get propGeometryX => 'X';

  @override
  String get propGeometryY => 'Y';

  @override
  String get propItalic => 'Miring';

  @override
  String get propItalicLetter => 'I';

  @override
  String get propLimitedCharacters => 'Karakter terbatas';

  @override
  String get propLineEnd => 'Ujung garis';

  @override
  String get propLineEndingButt => 'Rata';

  @override
  String get propLineEndingCircle => 'Lingkaran';

  @override
  String get propLineEndingClosedArrow => 'Panah tertutup';

  @override
  String get propLineEndingClosedArrowRev => 'Panah tertutup (terbalik)';

  @override
  String get propLineEndingDiamond => 'Wajik';

  @override
  String get propLineEndingOpenArrow => 'Panah terbuka';

  @override
  String get propLineEndingOpenArrowRev => 'Panah terbuka (terbalik)';

  @override
  String get propLineEndingSlash => 'Garis miring';

  @override
  String get propLineEndingSquare => 'Persegi';

  @override
  String get propLineSpacing => 'Spasi baris';

  @override
  String get propLineStart => 'Awal garis';

  @override
  String get propLineType => 'Tipe garis';

  @override
  String get propRegion => 'Area yang ditandai';

  @override
  String get propRegionPolygon => 'Poligon';

  @override
  String get propRegionCloud => 'Awan';

  @override
  String get propLoadFont => 'Muat font…';

  @override
  String get propLoadFontSubtitle => 'Berkas TTF atau OTF';

  @override
  String get propMoreColors => 'Lebih banyak warna…';

  @override
  String get propMultiline => 'Banyak baris';

  @override
  String get propNoFill => 'Tanpa isian';

  @override
  String get propNoFontsFound => 'Tidak ada font yang ditemukan';

  @override
  String get propNoOutline => 'Tanpa garis luar';

  @override
  String get propOpacity => 'Opasitas';

  @override
  String get propOutline => 'Garis luar';

  @override
  String get propPageLabel => 'Halaman';

  @override
  String propPageNumber(int number) {
    return 'Halaman $number';
  }

  @override
  String get propPropertiesTitle => 'Properti';

  @override
  String get propRecentlyUsed => 'Baru digunakan';

  @override
  String get propScale => 'Skala';

  @override
  String get propSearchFonts => 'Cari font';

  @override
  String get propSectionAllFonts => 'Semua font';

  @override
  String get propSectionAppearance => 'Tampilan';

  @override
  String get propSectionContent => 'Konten';

  @override
  String get propSectionComments => 'Komentar';

  @override
  String get propSectionFormField => 'Bidang formulir';

  @override
  String get propSectionInThisDocument => 'Dalam dokumen ini';

  @override
  String get propSectionPositionSize => 'Posisi & ukuran (pt)';

  @override
  String get propSectionSelection => 'Pilihan';

  @override
  String get propSectionText => 'Teks';

  @override
  String get propSelectAnnotationPrompt =>
      'Pilih anotasi untuk melihat propertinya';

  @override
  String get propSize => 'Ukuran';

  @override
  String get propStandardPdfFont => 'Font PDF standar';

  @override
  String get propStroke => 'Garis';

  @override
  String get propStyle => 'Gaya';

  @override
  String get propSystemFont => 'Font sistem';

  @override
  String get propType => 'Tipe';

  @override
  String get propUnderline => 'Garis bawah';

  @override
  String get propVaries => 'Bervariasi';

  @override
  String get redo => 'Ulangi';

  @override
  String get reflowNoContent => 'Tidak ada konten yang dapat diekstrak';

  @override
  String reflowPageLabel(int number) {
    return 'Halaman $number';
  }

  @override
  String get reflowSaveOrShare => 'Simpan atau bagikan';

  @override
  String get reflowViewFigure => 'Lihat gambar';

  @override
  String get remove => 'Hapus';

  @override
  String get rename => 'Ganti nama';

  @override
  String get reset => 'Setel ulang';

  @override
  String get save => 'Simpan';

  @override
  String get sbarActionJavaScript => 'JavaScript';

  @override
  String sbarActionPage(int page) {
    return 'Halaman $page';
  }

  @override
  String get sbarCallout => 'Keterangan';

  @override
  String get sbarFieldButton => 'Bidang tombol';

  @override
  String get sbarFieldChoice => 'Bidang pilihan';

  @override
  String get sbarFieldGeneric => 'Bidang formulir';

  @override
  String get sbarFieldSignature => 'Bidang tanda tangan';

  @override
  String get sbarFieldText => 'Bidang teks';

  @override
  String get sbarStateAccepted => 'Diterima';

  @override
  String get sbarStateCancelled => 'Dibatalkan';

  @override
  String get sbarStateMarked => 'Ditandai';

  @override
  String get sbarStateRejected => 'Ditolak';

  @override
  String get sbarStateResolved => 'Diselesaikan';

  @override
  String get sbarStateUnmarked => 'Tak ditandai';

  @override
  String get searchAnnotations => 'Cari anotasi';

  @override
  String get searchClearSearch => 'Bersihkan pencarian';

  @override
  String get searchEmptyHint =>
      'Cari dokumen untuk menampilkan setiap kecocokan di sini';

  @override
  String get searchMatchCase => 'Cocokkan huruf besar/kecil';

  @override
  String searchMatchCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count kecocokan',
      one: '1 kecocokan',
    );
    return '$_temp0';
  }

  @override
  String get searchNextMatch => 'Kecocokan berikutnya';

  @override
  String searchNoMatches(String query) {
    return 'Tidak ada kecocokan untuk “$query”';
  }

  @override
  String searchPageHeader(int page) {
    return 'Halaman $page';
  }

  @override
  String get searchPreviousMatch => 'Kecocokan sebelumnya';

  @override
  String get searchRegex => 'Ekspresi reguler';

  @override
  String get searchReplace => 'Ganti';

  @override
  String get searchReplaceAll => 'Ganti semua';

  @override
  String get searchReplaceHint => 'Ganti dengan';

  @override
  String get searchReplaceNotTargetable =>
      'Kecocokan itu tidak dapat diganti sendiri — gunakan Ganti semua, atau edit dengan alat konten';

  @override
  String searchReplaced(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count kecocokan diganti',
      one: '1 kecocokan diganti',
      zero: 'Tidak ada yang diganti',
    );
    return '$_temp0';
  }

  @override
  String get searchRedact => 'Tandai untuk disensor';

  @override
  String get searchRedactMark => 'Tandai';

  @override
  String get searchRedactMarkAll => 'Tandai semua';

  @override
  String get searchRedactHint =>
      'Tanda tetap dapat ditinjau hingga Anda menerapkan sensor';

  @override
  String searchRedactMarked(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count kecocokan ditandai untuk disensor',
      one: '1 kecocokan ditandai untuk disensor',
      zero: 'Sudah ditandai',
    );
    return '$_temp0';
  }

  @override
  String get searchResultsTitle => 'Hasil pencarian';

  @override
  String get searchWholeWord => 'Seluruh kata';

  @override
  String get shellControls => 'Kontrol';

  @override
  String get shellDefaultAuthor => 'Penulis bawaan…';

  @override
  String get formXfaUnsupportedNotice =>
      'Formulir ini menggunakan XFA, yang tidak dapat diisi di sini, sehingga bidangnya tidak muncul. Buka di aplikasi yang mendukung formulir XFA untuk mengisinya.';

  @override
  String get shellHighlightFormFields => 'Sorot bidang formulir';

  @override
  String get shellKeyboardShortcutsMenu => 'Pintasan papan ketik…';

  @override
  String get shellKeyboardShortcutsTitle => 'Pintasan papan ketik';

  @override
  String get shellShortcutsSearchHint => 'Cari pintasan';

  @override
  String shellShortcutsNoMatches(String query) {
    return 'Tidak ada pintasan yang cocok dengan “$query”';
  }

  @override
  String get shellShortcutGroupSelect => 'Pilih';

  @override
  String get shellShortcutGroupMarkup => 'Markah';

  @override
  String get shellShortcutGroupDraw => 'Gambar';

  @override
  String get shellShortcutGroupShapes => 'Bentuk';

  @override
  String get shellShortcutGroupInsert => 'Sisipkan';

  @override
  String get shellShortcutGroupMeasure => 'Ukur';

  @override
  String get shellShortcutGroupEdit => 'Edit';

  @override
  String get shellNotSet => 'Tidak diatur';

  @override
  String get shellPageColor => 'Warna halaman…';

  @override
  String get shellPageGrid => 'Kisi halaman';

  @override
  String get shellViewPages => 'Halaman';

  @override
  String get shellPanelAnnotations => 'Anotasi';

  @override
  String get shellPanelBookmarks => 'Markah';

  @override
  String get shellPanelPages => 'Halaman';

  @override
  String get shellPanelProperties => 'Properti';

  @override
  String get shellPanelSearchResults => 'Hasil pencarian';

  @override
  String get shellPanels => 'Panel';

  @override
  String get shellPressAKey => 'Tekan sebuah tombol';

  @override
  String get shellPressLetterKeyHint =>
      'Tekan tombol huruf, atau Delete untuk menghapus.';

  @override
  String get shellReflow => 'Alir ulang';

  @override
  String get shellReflowText => 'Alir ulang teks';

  @override
  String get shellResetZoom => 'Setel ulang zoom';

  @override
  String get shellSectionShell => 'Cangkang';

  @override
  String get shellSectionView => 'Tampilan';

  @override
  String get shellSettings => 'Pengaturan';

  @override
  String get shellShowAnnotations => 'Tampilkan anotasi';

  @override
  String get shellShowScrollbarChapters => 'Tampilkan bab pada bilah gulir';

  @override
  String get shellTwoPageView => 'Tampilan dua halaman';

  @override
  String get shellTwoPageCover => 'Tampilkan halaman sampul terpisah';

  @override
  String get shellTabHere => 'Tab di sini';

  @override
  String get shellUnbound => 'Tak terikat';

  @override
  String get shellZoom => 'Zoom';

  @override
  String sidebarByAuthor(String author) {
    return 'oleh $author';
  }

  @override
  String get sidebarCancelSelection => 'Batalkan pilihan';

  @override
  String get sidebarClearSearch => 'Bersihkan pencarian';

  @override
  String get sidebarFilter => 'Filter anotasi';

  @override
  String get sidebarFilterType => 'Jenis';

  @override
  String get sidebarFilterAuthor => 'Penulis';

  @override
  String get sidebarFilterClear => 'Hapus filter';

  @override
  String get sidebarDeleteSelected => 'Hapus yang dipilih';

  @override
  String get sidebarDeleteSignature => 'Hapus tanda tangan';

  @override
  String get sidebarLockAnnotation => 'Kunci';

  @override
  String get sidebarUnlockAnnotation => 'Buka kunci';

  @override
  String get sidebarMore => 'Lainnya';

  @override
  String get sidebarNoAnnotations => 'Tidak ada anotasi';

  @override
  String get sidebarNoMatchingAnnotations => 'Tidak ada anotasi yang cocok';

  @override
  String sidebarPageHeader(int number) {
    return 'Halaman $number';
  }

  @override
  String get sidebarRemoveSignatureBody =>
      'Ini menghapus tanda tangan digital dari dokumen. Anda dapat mengurungkan tindakan ini.';

  @override
  String sidebarRemoveSignatureBodyNamed(String name) {
    return 'Ini menghapus tanda tangan digital oleh \"$name\" dari dokumen. Anda dapat mengurungkan tindakan ini.';
  }

  @override
  String get sidebarRemoveSignatureTitle => 'Hapus tanda tangan?';

  @override
  String get sidebarReopen => 'Buka kembali';

  @override
  String get sidebarReply => 'Balas';

  @override
  String get sidebarResolve => 'Selesaikan';

  @override
  String get sidebarSearchHint => 'Cari anotasi';

  @override
  String sidebarSelectedCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count dipilih',
      one: '$count dipilih',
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
  String get sidebarWriteReplyHint => 'Tulis balasan…';

  @override
  String get markupsTitle => 'Daftar markup';

  @override
  String get markupsSearchHint => 'Cari markup';

  @override
  String get markupsEmpty => 'Belum ada markup';

  @override
  String get markupsNoMatches => 'Tidak ada markup yang cocok';

  @override
  String markupsCount(int shown, int total) {
    return '$shown dari $total';
  }

  @override
  String get markupsReading => 'Membaca markup…';

  @override
  String get markupsSubject => 'Subjek';

  @override
  String get markupsPageLabel => 'Label halaman';

  @override
  String get markupsComment => 'Komentar';

  @override
  String get markupsStatus => 'Status';

  @override
  String get markupsMeasurement => 'Pengukuran';

  @override
  String get markupsReplies => 'Balasan';

  @override
  String get markupsLocked => 'Terkunci';

  @override
  String get markupsCreated => 'Dibuat';

  @override
  String get markupsModified => 'Diubah';

  @override
  String get markupsValue => 'Nilai';

  @override
  String get markupsUnit => 'Satuan';

  @override
  String get markupsCurrentPage => 'Halaman saat ini';

  @override
  String get markupsSort => 'Urutkan';

  @override
  String get markupsSortAscending => 'Menaik';

  @override
  String get markupsSortDescending => 'Menurun';

  @override
  String get markupsSetStatus => 'Atur status';

  @override
  String get markupsExport => 'Ekspor CSV';

  @override
  String markupsExportShown(int count) {
    return 'Markup yang ditampilkan ($count)';
  }

  @override
  String markupsExportAll(int count) {
    return 'Semua markup ($count)';
  }

  @override
  String get sigTitle => 'Tanda tangan';

  @override
  String get sigUseTrackpad => 'Gunakan trackpad';

  @override
  String get sigTrackpadHint =>
      'Gambar di trackpad dengan satu jari. Tekan tombol apa saja jika sudah selesai.';

  @override
  String get signIdCreate => 'Buat';

  @override
  String get signIdEmail => 'Email (opsional)';

  @override
  String get signIdName => 'Nama';

  @override
  String get signIdNameHint =>
      'Nama Anda, seperti yang akan muncul pada tanda tangan';

  @override
  String get signIdNameRequired => 'Masukkan nama';

  @override
  String get signIdOrganization => 'Organisasi (opsional)';

  @override
  String get signIdSelfSignedInfo =>
      'Ini membuat identitas yang ditandatangani sendiri. Tanda tangan akan terbaca sebagai \"ditandatangani, validitas tidak diketahui\" di Adobe Acrobat dan pembaca lainnya - sama seperti ID yang mereka tandatangani sendiri. Tanda centang hijau memerlukan CA berbayar yang tepercaya secara publik.';

  @override
  String get signIdTitle => 'Buat identitas penanda tangan';

  @override
  String get stampBox => 'Kotak';

  @override
  String get stampCircle => 'Lingkaran';

  @override
  String get stampCustomCaption => 'Stempel kustom';

  @override
  String get stampDateFormat => 'Format tanggal';

  @override
  String get stampDeleteComponent => 'Hapus komponen terpilih';

  @override
  String get stampDeleteStamp => 'Hapus stempel';

  @override
  String get stampEditStamp => 'Edit stempel';

  @override
  String get stampExport => 'Ekspor…';

  @override
  String get stampFieldDate => 'Tanggal';

  @override
  String get stampFieldDateTime => 'Tanggal & waktu';

  @override
  String get stampFieldTime => 'Waktu';

  @override
  String get stampFieldUsername => 'Nama pengguna';

  @override
  String get stampFont => 'Font';

  @override
  String get stampFontBold => 'Tebal';

  @override
  String get stampFontItalic => 'Miring';

  @override
  String get stampHeight => 'Tinggi';

  @override
  String get stampImage => 'Gambar';

  @override
  String get stampImport => 'Impor…';

  @override
  String get stampInsertField => 'Sisipkan bidang';

  @override
  String get stampMoreColors => 'Lebih banyak warna…';

  @override
  String get stampNewStamp => 'Stempel baru…';

  @override
  String get stampNewStampTitle => 'Stempel baru';

  @override
  String get stampSavedToCollection => 'Disimpan ke stempel';

  @override
  String get stampSelectTextToEdit => 'Pilih teks untuk diedit';

  @override
  String get stampSelectedText => 'Teks terpilih';

  @override
  String get stampSignature => 'Tanda tangan';

  @override
  String get stampStamps => 'Stempel';

  @override
  String get stampText => 'Teks';

  @override
  String get stampTime12Hour => '12 jam';

  @override
  String get stampTime24Hour => '24 jam';

  @override
  String get stampTimeFormat => 'Format waktu';

  @override
  String get stampWidth => 'Lebar';

  @override
  String get takeoffArea => 'Luas';

  @override
  String get takeoffCount => 'Jumlah';

  @override
  String get takeoffEmpty => 'Belum ada pengukuran.';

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
      other: '$count item',
      one: '$count item',
    );
    return '$_temp0';
  }

  @override
  String get takeoffLength => 'Panjang';

  @override
  String get takeoffTitle => 'Takeoff';

  @override
  String get tbAddInkAnnotation => 'Tambah anotasi tinta';

  @override
  String get tbAlign => 'Rata';

  @override
  String get tbAlignBottom => 'Rata bawah';

  @override
  String get tbAlignHorizontalCenters => 'Ratakan pusat horizontal';

  @override
  String get tbAlignLeft => 'Rata kiri';

  @override
  String get tbAlignRight => 'Rata kanan';

  @override
  String get tbAlignTop => 'Rata atas';

  @override
  String get tbAlignVerticalCenters => 'Ratakan pusat vertikal';

  @override
  String get tbAnnotationsFlattened => 'Anotasi diratakan ke dalam halaman';

  @override
  String get tbApplyRedactionsMessage =>
      'Konten yang ditandai akan dihapus secara permanen dari dokumen. Ini tidak dapat diurungkan.';

  @override
  String get tbApplyRedactionsTitle => 'Terapkan redaksi?';

  @override
  String get tbApplyRedactionsTooltip =>
      'Terapkan redaksi (tidak dapat dibatalkan)';

  @override
  String get tbFindToRedact => 'Cari teks untuk disensor';

  @override
  String get tbAutosizeTextBox => 'Ukuran otomatis kotak teks (Alt+Z)';

  @override
  String get tbAutosizeTextFont => 'Sesuaikan font ke kotak teks';

  @override
  String get tbCalibrateScaleHint =>
      'Gambar garis dengan panjang yang diketahui untuk mengkalibrasi skala.';

  @override
  String get tbCharSpacing => 'Spasi karakter';

  @override
  String get tbCheckBoxOption => 'Kotak centang';

  @override
  String get tbCheckMarksOnDocument => 'Tanda centang pada dokumen';

  @override
  String get tbCropImage => 'Pangkas gambar';

  @override
  String get tbCroppingImage => 'Memangkas gambar';

  @override
  String get tbCropApply => 'Terapkan pangkas';

  @override
  String get tbCropCancel => 'Batalkan pangkas';

  @override
  String get tbCropReset => 'Atur ulang pangkas';

  @override
  String get tbColorLabel => 'Warna';

  @override
  String get tbColorProcessingTooltip =>
      'Pemrosesan warna - cari dan ganti warna konten halaman';

  @override
  String tbColorsReplaced(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Mengganti $count warna',
      one: 'Mengganti 1 warna',
      zero: 'Tidak ada warna cocok yang ditemukan',
    );
    return '$_temp0';
  }

  @override
  String get tbConvertToCheckBox => 'Ubah menjadi kotak centang';

  @override
  String get tbConvertToImageButton => 'Ubah menjadi tombol gambar';

  @override
  String get tbConvertToTextField => 'Ubah menjadi bidang teks';

  @override
  String get tbCornerRadius => 'Radius sudut';

  @override
  String tbDeleteAnnotations(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Hapus $count anotasi',
      one: 'Hapus anotasi',
    );
    return '$_temp0';
  }

  @override
  String get tbDeleteElement => 'Hapus elemen';

  @override
  String get tbDeleteField => 'Hapus bidang';

  @override
  String get tbDiscardDrawing => 'Buang gambar';

  @override
  String get tbDistributeHorizontally => 'Distribusikan horizontal';

  @override
  String get tbDistributeVertically => 'Distribusikan vertikal';

  @override
  String get tbDrawNewSignature => 'Gambar tanda tangan baru…';

  @override
  String get tbEditAnnotationText => 'Edit teks anotasi';

  @override
  String get tbEditTextStyle => 'Edit teks & gaya';

  @override
  String get tbElement => 'Elemen';

  @override
  String get tbEraserSize => 'Ukuran penghapus';

  @override
  String get tbFieldActions => 'Tindakan bidang';

  @override
  String get tbFieldName => 'Nama bidang';

  @override
  String tbFieldNamed(String name) {
    return 'Bidang: $name';
  }

  @override
  String get tbFieldValue => 'Nilai bidang';

  @override
  String get tbFill => 'Isian';

  @override
  String get tbFingerDraws =>
      'Jari menggambar - ketuk agar menggulir sebagai gantinya';

  @override
  String get tbFingerScrolls =>
      'Jari menggulir (pena menggambar) - ketuk agar menggambar';

  @override
  String get tbFlattenAnnotationsTooltip => 'Ratakan anotasi ke dalam halaman';

  @override
  String get tbFlattenForm => 'Ratakan formulir';

  @override
  String get tbFlattenFormBakeValues =>
      'Ratakan formulir - satukan nilai ke dalam halaman';

  @override
  String get tbFlattenLabel => 'Ratakan';

  @override
  String get tbFont => 'Font';

  @override
  String get tbFontSize => 'Ukuran font';

  @override
  String get tbFontWidth => 'Lebar font';

  @override
  String get tbFormFieldsFlattened =>
      'Bidang formulir diratakan ke dalam halaman';

  @override
  String get tbGroupDraw => 'Gambar';

  @override
  String get tbGroupEdit => 'Edit';

  @override
  String get tbGroupInsert => 'Sisipkan';

  @override
  String get tbGroupMarkup => 'Markah';

  @override
  String get tbGroupMeasure => 'Ukur';

  @override
  String get tbGroupSelect => 'Pilih';

  @override
  String get tbGroupShapes => 'Bentuk';

  @override
  String get tbImageButtonOption => 'Tombol gambar';

  @override
  String get tbLineEnd => 'Ujung garis';

  @override
  String get tbLineSpacing => 'Spasi baris';

  @override
  String get tbLineStart => 'Awal garis';

  @override
  String get tbLineType => 'Tipe garis';

  @override
  String get tbManageStamps => 'Kelola stempel…';

  @override
  String get tbMarkupHighlight => 'Sorot';

  @override
  String get tbMarkupHighlightTip => 'Sorot pilihan';

  @override
  String get tbMarkupSquiggly => 'Garis bawah bergelombang';

  @override
  String get tbMarkupSquigglyTip => 'Garis bawah bergelombang pada pilihan';

  @override
  String get tbMarkupStrikeOut => 'Coret';

  @override
  String get tbMarkupStrikeOutTip => 'Coret pilihan';

  @override
  String get tbMarkupUnderline => 'Garis bawah';

  @override
  String get tbMarkupUnderlineTip => 'Garis bawah pilihan';

  @override
  String get tbMoreColors => 'Lebih banyak warna…';

  @override
  String get tbNameArrow => 'Panah';

  @override
  String get tbNameCallout => 'Keterangan';

  @override
  String get tbNameCloudCallout => 'Keterangan awan';

  @override
  String get tbNameCloudPolygon => 'Poligon awan';

  @override
  String get tbNameCount => 'Jumlah';

  @override
  String get tbNameDigitalSignature => 'Tanda tangan digital';

  @override
  String get tbNameDraw => 'Gambar';

  @override
  String get tbNameEllipse => 'Elips';

  @override
  String get tbNameEraser => 'Hapus goresan tinta';

  @override
  String get tbNameHand => 'Tangan';

  @override
  String get tbNameHighlight => 'Sorot';

  @override
  String get tbNameImage => 'Gambar';

  @override
  String get tbNameLine => 'Garis';

  @override
  String get tbNameMeasureAngle => 'Ukur sudut';

  @override
  String get tbNameMeasureArc => 'Ukur panjang busur';

  @override
  String get tbNameMeasureCustom => 'Ukuran khusus (ketik nilai)';

  @override
  String get tbNameMeasureArea => 'Ukur luas';

  @override
  String get tbNameMeasureDistance => 'Ukur jarak';

  @override
  String get tbNameMeasurePerimeter => 'Ukur keliling';

  @override
  String get tbNameMeasureSlope => 'Ukur kemiringan (naik/mendatar)';

  @override
  String get tbNameMeasureVolume => 'Ukur volume (luas × kedalaman)';

  @override
  String get tbNameNote => 'Catatan';

  @override
  String get tbNamePolygon => 'Poligon';

  @override
  String get tbNamePolyline => 'Garis banyak';

  @override
  String get tbNameRectangle => 'Persegi panjang';

  @override
  String get tbNameSelect => 'Pilih';

  @override
  String get tbNameSignature => 'Tanda tangan';

  @override
  String get tbNameStamp => 'Stempel';

  @override
  String get tbNameTextBox => 'Kotak teks';

  @override
  String get tbNewFieldType =>
      'Tipe bidang baru - seret pada halaman untuk menambahkannya';

  @override
  String get tbNoAnnotationsToFlatten => 'Tidak ada anotasi untuk diratakan';

  @override
  String get tbNoCustomStamps => 'Tidak ada stempel kustom';

  @override
  String get tbNoFormFieldsToFlatten =>
      'Tidak ada bidang formulir untuk diratakan';

  @override
  String get tbNoRedactionsToApply => 'Tidak ada redaksi untuk diterapkan';

  @override
  String get tbNoteTitle => 'Catatan';

  @override
  String get tbOpacity => 'Opasitas';

  @override
  String get tbOutline => 'Garis luar';

  @override
  String get tbPatternScale => 'Skala pola';

  @override
  String get tbPickColorFromPage => 'Pilih warna dari halaman';

  @override
  String get tbRedactAsImages => 'Ganti halaman yang disensor dengan gambar';

  @override
  String get tbRedactAsImagesDetail =>
      'Paling aman: hanya gambar dari setiap halaman yang disensor yang disimpan. Teks di halaman tersebut tidak dapat lagi dipilih atau dicari, dan ukuran file bertambah.';

  @override
  String get tbRedactionsApplied => 'Redaksi diterapkan';

  @override
  String get tbRedoShortcut => 'Ulangi (⇧⌘Z)';

  @override
  String get tbReflowFailed =>
      'Tidak dapat mengalirkan ulang - ini bukan paragraf satu kolom yang dapat dibungkus ulang alat ini. Coba Ganti teks sebagai gantinya.';

  @override
  String get tbConvertToFreeText => 'Ubah menjadi kotak teks';

  @override
  String get tbReflowParagraph => 'Alir ulang paragraf';

  @override
  String get tbRenameField => 'Ganti nama bidang';

  @override
  String get tbRenameFieldEllipsis => 'Ganti nama bidang…';

  @override
  String get tbReplaceImage => 'Ganti gambar';

  @override
  String get tbReplaceImageFailed => 'Tidak dapat mengganti gambar';

  @override
  String get tbReplaceText => 'Ganti teks';

  @override
  String get tbSaveImage => 'Simpan gambar';

  @override
  String get tbSaveShortcut => 'Simpan… (⌘S / Ctrl+S)';

  @override
  String get tbScale => 'Skala';

  @override
  String get tbSelectTextForMarkup => 'Pilih teks untuk menggunakan markah';

  @override
  String tbSelectionCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count dipilih',
      one: 'Pilihan',
    );
    return '$_temp0';
  }

  @override
  String get tbSetEllipsis => 'Atur…';

  @override
  String get tbStamp => 'Stempel';

  @override
  String get tbStampText => 'Teks stempel';

  @override
  String get tbStrokeOpacityFont => 'Garis, opasitas, font';

  @override
  String get tbStrokeWidthLabel => 'Lebar garis';

  @override
  String tbStrokeWidthPreset(String width) {
    return 'Garis $width';
  }

  @override
  String get tbStyle => 'Gaya';

  @override
  String get tbTakeoffTotals => 'Total takeoff';

  @override
  String get tbTextBorder => 'Batas teks';

  @override
  String get tbTextColour => 'Warna teks';

  @override
  String get tbTextFieldOption => 'Bidang teks';

  @override
  String get tbTextFill => 'Isian teks';

  @override
  String get tbTextStyleEllipsis => 'Gaya teks…';

  @override
  String get tbTextTitle => 'Teks';

  @override
  String get tbTipCallout =>
      'Keterangan - seret dari titik ke tempat kotak berada';

  @override
  String get tbTipCloudCallout =>
      'Keterangan awan - seret awan di sekitar area, lalu ketik catatan';

  @override
  String get tbTipContent => 'Edit konten halaman';

  @override
  String get tbTipCount =>
      'Jumlah - ketuk untuk menaruh tanda centang dan menghitungnya';

  @override
  String get tbTipDigitalSignature =>
      'Tanda tangan digital - seret kotak untuk menempatkan dan menandatangani';

  @override
  String get tbTipForm =>
      'Bidang formulir - ketuk untuk memilih, ketuk dua kali untuk mengisi, seret untuk menambah';

  @override
  String get tbTipHighlightDraw => 'Sorot - gambar bebas';

  @override
  String get tbTipImage =>
      'Gambar - ketuk untuk menempatkan, atau seret membentuk kotak';

  @override
  String get tbTipMeasureAngle => 'Ukur sudut - klik tiga titik';

  @override
  String get tbTipMeasureArc => 'Ukur panjang busur - klik tiga titik';

  @override
  String get tbTipRedact => 'Redaksi - seret sebuah area, lalu terapkan';

  @override
  String get tbTipSignature =>
      'Tanda tangan - ketuk halaman untuk menempatkannya';

  @override
  String get tbTipSnapshot =>
      'Cuplikan - seret sebuah area untuk menangkapnya (tempel kembali sebagai vektor)';

  @override
  String get tbToolContent => 'Konten';

  @override
  String get tbToolForm => 'Formulir';

  @override
  String get tbToolRedact => 'Redaksi';

  @override
  String get tbToolSnapshot => 'Cuplikan';

  @override
  String get tbTools => 'Alat';

  @override
  String get tbTotals => 'Total';

  @override
  String get tbTypeTextEachTime => 'Ketik teks setiap kali';

  @override
  String get tbUnderline => 'Garis bawah';

  @override
  String get tbUndoShortcut => 'Urungkan (⌘Z)';

  @override
  String get textStyleFont => 'Font';

  @override
  String get textStyleFontSize => 'Ukuran font';

  @override
  String get textStyleKeep => 'pertahankan';

  @override
  String get textStyleStyle => 'Gaya';

  @override
  String get textStyleText => 'Teks';

  @override
  String get textStyleTextFill => 'Isian teks';

  @override
  String get textStyleTitle => 'Edit teks & gaya';

  @override
  String get thumbAddPage => 'Tambah halaman';

  @override
  String get thumbClearSelection => 'Bersihkan pilihan';

  @override
  String thumbCopyPages(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Salin $count halaman',
      one: 'Salin halaman',
    );
    return '$_temp0';
  }

  @override
  String get thumbCopySelectedPages => 'Salin halaman terpilih';

  @override
  String thumbCutPages(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Potong $count halaman',
      one: 'Potong halaman',
    );
    return '$_temp0';
  }

  @override
  String get thumbCutSelectedPages => 'Potong halaman terpilih';

  @override
  String thumbDeletePages(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Hapus $count halaman',
      one: 'Hapus halaman',
    );
    return '$_temp0';
  }

  @override
  String get thumbDeleteSelectedPages => 'Hapus halaman terpilih';

  @override
  String thumbDuplicatePages(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Gandakan $count halaman',
      one: 'Gandakan halaman',
    );
    return '$_temp0';
  }

  @override
  String get thumbExportPagesEllipsis => 'Ekspor halaman…';

  @override
  String thumbExportPagesMenu(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Ekspor $count halaman…',
      one: 'Ekspor halaman…',
    );
    return '$_temp0';
  }

  @override
  String get thumbExportSelectedPages => 'Ekspor halaman terpilih';

  @override
  String get thumbInsertBlankAfter => 'Sisipkan halaman kosong setelahnya';

  @override
  String get thumbInsertBlankBefore => 'Sisipkan halaman kosong sebelumnya';

  @override
  String get thumbInsertFileFailed => 'Tidak dapat menyisipkan berkas itu.';

  @override
  String get thumbInsertPdf => 'Sisipkan PDF…';

  @override
  String get thumbPageActions => 'Tindakan halaman';

  @override
  String thumbPageNumber(int number) {
    return 'Halaman $number';
  }

  @override
  String get thumbPages => 'Halaman';

  @override
  String thumbPastePages(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Tempel $count halaman',
      one: 'Tempel halaman',
    );
    return '$_temp0';
  }

  @override
  String get thumbRotate180 => 'Putar 180°';

  @override
  String get thumbRotateLeft => 'Putar ke kiri';

  @override
  String get thumbRotatePageRight => 'Putar halaman ke kanan';

  @override
  String get thumbRotateRight => 'Putar ke kanan';

  @override
  String get thumbRotateSelectedLeft => 'Putar halaman terpilih ke kiri';

  @override
  String get thumbRotateSelectedRight => 'Putar halaman terpilih ke kanan';

  @override
  String thumbSelectedCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count dipilih',
      one: '$count dipilih',
    );
    return '$_temp0';
  }

  @override
  String get undo => 'Urungkan';

  @override
  String get viewerEditFontUnsafe =>
      'Font atau enkode PDF ini tidak dapat diedit dengan aman.';

  @override
  String get viewerEditNeedsSinglePage =>
      'Pengeditan memerlukan pilihan pada satu halaman.';

  @override
  String get viewerEditNotEditableRun =>
      'Pilihan ini bukan satu deret teks konten halaman yang dapat diedit.';

  @override
  String get viewerEditStyleUnchangeable =>
      'Font PDF ini dapat diketik ulang, tetapi gayanya tidak dapat diubah.';

  @override
  String get viewerEditTextStyle => 'Edit teks & gaya';

  @override
  String get viewerMarkup => 'Markah';

  @override
  String get viewerMarkupHighlight => 'Sorot';

  @override
  String get viewerMarkupSquiggly => 'Bergelombang';

  @override
  String get viewerMarkupStrikeOut => 'Coret';

  @override
  String get viewerMarkupUnderline => 'Garis bawah';

  @override
  String get viewerSelectAll => 'Pilih semua';

  @override
  String get annotationLibraryTitle => 'Pustaka anotasi';

  @override
  String get annotationLibraryEmpty => 'Tidak ada anotasi tersimpan.';

  @override
  String get annotationLibraryHelp =>
      'Pilih anotasi yang didukung, lalu pilih “Simpan ke pustaka anotasi” dari menunya. Tautan dan bidang formulir tidak dapat disimpan.';

  @override
  String get annotationLibrarySave => 'Simpan ke pustaka anotasi';

  @override
  String get annotationLibrarySaveTitle => 'Simpan anotasi';

  @override
  String get annotationLibraryRenameTitle => 'Ganti nama item pustaka';

  @override
  String get annotationLibrarySearchHint => 'Cari di pustaka';

  @override
  String get annotationLibraryNoMatches => 'Tidak ada anotasi yang cocok.';

  @override
  String get annotationLibraryUngrouped => 'Tanpa grup';

  @override
  String get annotationLibraryChooseGroup => 'Pindahkan ke grup';

  @override
  String get annotationLibraryNewGroup => 'Grup baru…';

  @override
  String get annotationLibraryGroupTitle => 'Grup anotasi baru';

  @override
  String get annotationLibraryRenameGroupTitle => 'Ganti nama grup anotasi';

  @override
  String get annotationLibraryRemoveGroup => 'Hapus grup';

  @override
  String get annotationLibraryPlacementHint =>
      'Klik halaman untuk menempatkan. Tekan Escape untuk membatalkan.';

  @override
  String get annotationLibraryCustomStamps => 'Stempel khusus…';

  @override
  String get signatureLibraryManage => 'Kelola tanda tangan';

  @override
  String get signatureLibraryRenameTitle => 'Ganti nama tanda tangan';

  @override
  String get signatureLibraryEmpty => 'Tidak ada tanda tangan tersimpan.';

  @override
  String get splitTitle => 'Pisahkan PDF…';

  @override
  String get splitHelp =>
      'Masukkan rentang halaman yang dipisahkan koma. Setiap rentang menghasilkan PDF terpisah.';

  @override
  String get splitRanges => 'Rentang halaman';

  @override
  String splitInvalidRanges(int count) {
    return 'Gunakan halaman 1–$count, dipisahkan koma. Rentang harus berurutan naik.';
  }

  @override
  String get splitConfirm => 'Pisahkan';

  @override
  String get splitFailed => 'PDF ini tidak dapat dipisahkan.';

  @override
  String get guidesSnapHint =>
      'Jepret tepi dan pusat anotasi • Tahan Alt untuk melewati';

  @override
  String get tbToolContentDelete => 'Hapus';

  @override
  String get tbTipContentDelete =>
      'Hapus konten — seret persegi panjang, atau klik titik sudut poligon dan klik dua kali untuk selesai';

  @override
  String get menuConvertToRadioGroup => 'Ubah menjadi grup radio';

  @override
  String get menuConvertToComboBox => 'Ubah menjadi kotak kombo';

  @override
  String get menuConvertToListBox => 'Ubah menjadi kotak daftar';

  @override
  String get menuConvertToSignatureField => 'Ubah menjadi bidang tanda tangan';

  @override
  String get menuEditOptions => 'Edit opsi…';

  @override
  String get menuAddRadioButton => 'Tambahkan tombol ke grup';

  @override
  String get formOptionsTitle => 'Opsi bidang';

  @override
  String get formOptionsExportValue => 'Nilai ekspor';

  @override
  String get formOptionsDisplayText => 'Teks tampilan';

  @override
  String get formOptionsAllowCustomText => 'Izinkan teks kustom';

  @override
  String get formOptionsMultiSelect => 'Izinkan pilihan ganda';

  @override
  String get searchFieldHint => 'Cari';

  @override
  String progressiveOpenFailed(String error) {
    return 'Tidak dapat membuka dokumen: $error';
  }

  @override
  String get pageRangeExportTitle => 'Ekspor halaman';

  @override
  String get pageRangeExportConfirm => 'Ekspor';

  @override
  String get textStyleKeepFont => 'Pertahankan';

  @override
  String get guidesDialogTitle => 'Panduan, jepret, dan penggaris';

  @override
  String get guidesSmartAlignment => 'Panduan perataan cerdas';

  @override
  String get guidesPageRulers => 'Penggaris halaman';

  @override
  String get guidesPageRulersHint =>
      'Tampilkan ukuran dalam poin di tepi halaman';

  @override
  String get guidesVerticalCursorLine => 'Garis kursor vertikal';

  @override
  String get guidesHorizontalCursorLine => 'Garis kursor horizontal';

  @override
  String get guidesSnapToGrid => 'Jepret ke kisi';

  @override
  String get guidesSnapToGridHint => 'Tahan Alt untuk melewati jepret';

  @override
  String get guidesShowGrid => 'Tampilkan garis kisi';

  @override
  String get guidesShowGridHint => 'Hanya tampilan; tidak ditambahkan ke PDF';

  @override
  String get guidesGridSpacing => 'Jarak kisi';

  @override
  String guidesGridSpacingValue(String value) {
    return '$value pt';
  }

  @override
  String get shellCursorGuidesAndGrid => 'Panduan kursor dan kisi';

  @override
  String get commandSaveAs => 'Simpan sebagai…';

  @override
  String get dialogDismiss => 'Tutup';

  @override
  String get insertPagesTitle => 'Sisipkan halaman';

  @override
  String get insertPagesFiles => 'File';

  @override
  String get insertPagesAddFiles => 'Tambahkan file…';

  @override
  String get insertPagesSortByName => 'Urutkan menurut nama';

  @override
  String get insertPagesNoFiles =>
      'Tambahkan satu atau beberapa PDF untuk disisipkan.';

  @override
  String insertPagesOpenFailed(String names) {
    return 'Tidak dapat membuka $names. File mungkin rusak atau dilindungi kata sandi.';
  }

  @override
  String insertPagesFilePageCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count halaman',
      one: '1 halaman',
    );
    return '$_temp0';
  }

  @override
  String get insertPagesMoveUp => 'Pindah ke atas';

  @override
  String get insertPagesMoveDown => 'Pindah ke bawah';

  @override
  String get insertPagesRemoveFile => 'Hapus dari daftar';

  @override
  String get insertPagesRange => 'Halaman';

  @override
  String get insertPagesRangeHint => 'Semua (mis. 1-3, 7)';

  @override
  String insertPagesRangeInvalid(int count) {
    return 'Gunakan halaman 1–$count, mis. 1-3, 7';
  }

  @override
  String get insertPagesSubsetAll => 'Semua halaman';

  @override
  String get insertPagesSubsetOdd => 'Halaman ganjil';

  @override
  String get insertPagesSubsetEven => 'Halaman genap';

  @override
  String get insertPagesReverse => 'Urutan terbalik';

  @override
  String get insertPagesPlacement => 'Penempatan';

  @override
  String get insertPagesBefore => 'Sebelum';

  @override
  String get insertPagesAfter => 'Sesudah';

  @override
  String get insertPagesFirstPage => 'Halaman pertama';

  @override
  String get insertPagesLastPage => 'Halaman terakhir';

  @override
  String get insertPagesPage => 'Halaman';

  @override
  String get insertPagesPageNumber => 'Nomor halaman';

  @override
  String insertPagesOfCount(int count) {
    return 'dari $count';
  }

  @override
  String insertPagesPageInvalid(int count) {
    return 'Masukkan 1–$count';
  }

  @override
  String get insertPagesInterleave => 'Selang-seling halaman';

  @override
  String get insertPagesInterleaveHelp =>
      'Menyelang-nyelingkan halaman sisipan dan halaman yang ada mulai dari penempatan—misalnya untuk menggabungkan kembali halaman ganjil dan genap yang dipindai terpisah.';

  @override
  String get insertPagesRunInserted => 'Halaman sisipan tiap kali';

  @override
  String get insertPagesRunExisting => 'Halaman dokumen di antaranya';

  @override
  String get insertPagesIncludeBookmarks => 'Sertakan penanda';

  @override
  String get insertPagesBookmarkFiles => 'Tambahkan penanda untuk setiap file';

  @override
  String insertPagesSummary(int inserted, int total) {
    String _temp0 = intl.Intl.pluralLogic(
      inserted,
      locale: localeName,
      other: 'Menyisipkan $inserted halaman',
      one: 'Menyisipkan 1 halaman',
    );
    String _temp1 = intl.Intl.pluralLogic(
      total,
      locale: localeName,
      other: '$total halaman',
      one: '1 halaman',
    );
    return '$_temp0—dokumen akan memiliki $_temp1.';
  }

  @override
  String get insertPagesConfirm => 'Sisipkan';

  @override
  String get shellBakePageColor => 'Simpan warna halaman ke file';

  @override
  String get pageColorNotBakedSigned =>
      'Warna halaman tidak disimpan ke file: mengubah halaman akan membatalkan tanda tangannya.';

  @override
  String get table => 'Tabel';

  @override
  String get tableEdit => 'Edit tabel';

  @override
  String get tableRows => 'Baris';

  @override
  String get tableColumns => 'Kolom';

  @override
  String get tableStyle => 'Gaya tabel';

  @override
  String get tableStyleHint => 'Berlaku untuk seluruh tabel.';

  @override
  String get tableBackgroundColor => 'Warna latar';

  @override
  String get tableHeaderColor => 'Warna tajuk';

  @override
  String get tableTextColor => 'Warna huruf';

  @override
  String get tableGridLines => 'Garis kisi';

  @override
  String get tableGridColor => 'Warna kisi';

  @override
  String get tableGridWidth => 'Ketebalan kisi';

  @override
  String get tableHeaderRow => 'Baris judul';

  @override
  String get tableColumnWidth => 'Lebar kolom';

  @override
  String get tableRowHeight => 'Tinggi baris';

  @override
  String get tableSelectionHint =>
      'Klik sel untuk mengedit; Shift-klik untuk memilih rentang. Salin dan Tempel menukar nilai sel dengan Excel.';

  @override
  String get tableClipboardError =>
      'Tabel papan klip tidak valid atau melebihi 500 baris, 100 kolom, atau 20.000 sel.';

  @override
  String get duplicate => 'Duplikat';

  @override
  String thumbResizePages(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Ubah ukuran $count halaman…',
      one: 'Ubah ukuran halaman…',
    );
    return '$_temp0';
  }

  @override
  String thumbFlattenPages(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Ratakan $count halaman',
      one: 'Ratakan halaman',
    );
    return '$_temp0';
  }

  @override
  String pageResizeTitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Ubah ukuran $count halaman',
      one: 'Ubah ukuran halaman',
    );
    return '$_temp0';
  }

  @override
  String get pageResizeSize => 'Ukuran halaman';

  @override
  String get pageResizeCustom => 'Kustom';

  @override
  String get pageResizePortrait => 'Potret';

  @override
  String get pageResizeLandscape => 'Lanskap';

  @override
  String get pageResizeWidth => 'Lebar';

  @override
  String get pageResizeHeight => 'Tinggi';

  @override
  String get pageResizeScaleToFit => 'Skalakan konten agar pas';

  @override
  String get pageCropToContent => 'Pangkas ke konten…';

  @override
  String get pageCropScanning => 'Memeriksa halaman…';

  @override
  String get pageCropNothing =>
      'Tidak ada margin kosong yang dapat dipangkas dengan aman.';

  @override
  String get pageCropExplanation =>
      'Pemangkasan menyembunyikan margin kosong tanpa mengubah skala atau menghapus konten.';

  @override
  String get pageResizeKeepSize => 'Pertahankan ukuran konten';

  @override
  String get pageResizeConfirm => 'Ubah ukuran';

  @override
  String get pageResizeInvalid =>
      'Masukkan lebar dan tinggi antara 0 dan 200 inci.';

  @override
  String get thumbArrangePages => 'Urutkan ulang halaman…';

  @override
  String get pageArrangeTitle => 'Urutkan ulang halaman';

  @override
  String pageArrangeSelected(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count halaman dipilih',
    );
    return '$_temp0';
  }

  @override
  String get pageArrangeAll => 'Semua halaman';

  @override
  String get pageArrangeReverse => 'Balik urutan';

  @override
  String get pageArrangeReverseHint => 'Halaman terakhir lebih dulu.';

  @override
  String get pageArrangeInterleave => 'Selang-seling paruhan';

  @override
  String get pageArrangeInterleaveHint =>
      'Menyelang-nyeling paruh pertama dengan paruh kedua, satu halaman tiap kali.';

  @override
  String get pageArrangeInterleaveReversed =>
      'Selang-seling, paruh kedua dibalik';

  @override
  String get pageArrangeInterleaveReversedHint =>
      'Menggabungkan pindaian dua sisi yang sisi belakangnya keluar dari halaman terakhir.';

  @override
  String get pageArrangeSeparate => 'Pisahkan ganjil dan genap';

  @override
  String get pageArrangeSeparateHint =>
      'Posisi ganjil dulu, lalu genap. Membatalkan selang-seling.';

  @override
  String pageArrangePreview(String pages) {
    return 'Urutan baru: $pages';
  }

  @override
  String get pageArrangeUnchanged =>
      'Tidak ada yang berubah untuk halaman ini.';

  @override
  String get pageArrangeConfirm => 'Urutkan ulang';

  @override
  String get tbBarGrip =>
      'Seret untuk menambatkan, atau klik untuk memilih posisi';

  @override
  String get tbDockTop => 'Atas';

  @override
  String get tbDockBottom => 'Bawah';

  @override
  String get tbDockLeft => 'Kiri';

  @override
  String get tbDockRight => 'Kanan';

  @override
  String get tbDockWithMainToolbar => 'Bersama toolbar utama';

  @override
  String get tbStyleInToolBars => 'Di dalam bilah alat';

  @override
  String get tbSeparateStyleBar => 'Bilah gaya terpisah';

  @override
  String get tbToolbarLayout => 'Tata letak toolbar';

  @override
  String get tbToolbarLayoutMain => 'Toolbar utama';

  @override
  String get tbToolbarLayoutStyle => 'Kontrol gaya';

  @override
  String get tbToolbarLayoutStyleHint =>
      'Bilah gaya menyatukan warna, goresan, opasitas, dan font di satu tempat untuk setiap alat dan pilihan.';

  @override
  String get tbToolbarLayoutToolBars => 'Bilah alat';

  @override
  String get tbToolbarLayoutToolBarsHint =>
      'Bilah alat yang ditambatkan ke tepi tetap terbuka di sana. Bersama toolbar utama, bilah terbuka saat Anda memilih grupnya.';

  @override
  String get tbToolbarLayoutReset => 'Atur ulang tata letak';

  @override
  String get tbToolbarMode => 'Toolbar';

  @override
  String get tbToolbarDocked => 'Ditambatkan ke tepi';

  @override
  String get tbToolbarFloating => 'Mengambang di atas halaman';

  @override
  String get tbFloatingToolbar => 'Mengambang di atas halaman';

  @override
  String get tbPropertiesHint =>
      'Pilih alat atau pilih markup untuk melihat propertinya';

  @override
  String get tbToolbarLayoutPropertiesHint =>
      'Bilah properti menampilkan tindakan pilihan serta opsi dan gaya alat di satu tempat.';

  @override
  String get tbFloatingToolbars => 'Toolbar mengambang';

  @override
  String get tbFloatingToolbarsHint =>
      'Tampilkan toolbar mengambang di atas halaman, bukan ditambatkan ke tepi jendela';

  @override
  String get tbPackToolbars => 'Rapatkan bilah alat';

  @override
  String get tbPackToolbarsHint =>
      'Isi celah di baris sebelumnya agar bilah alat yang tertambat memakan lebih sedikit ruang. Bilah alat mungkin tampil tidak berurutan.';

  @override
  String get tbMainInHeader => 'Bilah alat utama di header';

  @override
  String get tbMainInHeaderHint =>
      'Tampilkan urungkan, ulangi, Tangan, dan Pilih di samping pencarian saat bilah alat tertambat di atas.';

  @override
  String get tbShowToolbarNames => 'Tampilkan nama bilah alat';

  @override
  String get tbShowToolbarNamesHint =>
      'Beri label tiap bilah alat tertambat (Markah, Gambar…) di samping alatnya. Nonaktif menghemat ruang; nama tetap ada di tooltip.';

  @override
  String get tbCustomizeToolbars => 'Sesuaikan bilah alat';

  @override
  String get tbCustomizeToolbarsHint =>
      'Tampilkan pegangan untuk menyeret bilah alat ke tepi lain atau mengurutkannya ulang. Klik Selesai bila sudah.';

  @override
  String get tbMoveEarlier => 'Pindah lebih awal';

  @override
  String get tbMoveLater => 'Pindah lebih akhir';
}
