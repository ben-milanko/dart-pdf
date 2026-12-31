/// Glyph-name tables for simple-font encodings (ISO 32000-1 Annex D).
///
/// The tables themselves live in `pdf_document`, one layer down, because the
/// content editor there needs the same code -> glyph name -> Unicode chain to
/// read and re-encode simple-font text (`SimpleFont`). This re-export keeps
/// the font engine's own imports unchanged.
library;

export 'package:pdf_document/pdf_document.dart'
    show
        cffStandardStrings,
        glyphNameUnicode,
        standardGlyphName,
        symbolUnicode,
        winAnsiGlyphName,
        zapfDingbatsUnicode;

/// ZapfDingbats AFM advances in thousandths of an em, starting at 0x20.
/// Zero leaves an unassigned slot at the font's missing width. Indexed by
/// the built-in encoding, not Unicode (PDF.js src/core/encodings.js and
/// src/core/metrics.js, ZapfDingbatsEncoding and ZapfDingbats).
const zapfDingbatsWidths = [
  278, 974, 961, 974, 980, 719, 789, 790, // 0x20
  791, 690, 960, 939, 549, 855, 911, 933, // 0x28
  911, 945, 974, 755, 846, 762, 761, 571, // 0x30
  677, 763, 760, 759, 754, 494, 552, 537, // 0x38
  577, 692, 786, 788, 788, 790, 793, 794, // 0x40
  816, 823, 789, 841, 823, 833, 816, 831, // 0x48
  923, 744, 723, 749, 790, 792, 695, 776, // 0x50
  768, 792, 759, 707, 708, 682, 701, 826, // 0x58
  815, 789, 789, 707, 687, 696, 689, 786, // 0x60
  787, 713, 791, 785, 791, 873, 761, 762, // 0x68
  762, 759, 759, 892, 892, 788, 784, 438, // 0x70
  138, 277, 415, 392, 392, 668, 668, 0, // 0x78
  390, 390, 317, 317, 276, 276, 509, 509, // 0x80
  410, 410, 234, 234, 334, 334, 0, 0, // 0x88
  0, 0, 0, 0, 0, 0, 0, 0, // 0x90
  0, 0, 0, 0, 0, 0, 0, 0, // 0x98
  0, 732, 544, 544, 910, 667, 760, 760, // 0xA0
  776, 595, 694, 626, 788, 788, 788, 788, // 0xA8
  788, 788, 788, 788, 788, 788, 788, 788, // 0xB0
  788, 788, 788, 788, 788, 788, 788, 788, // 0xB8
  788, 788, 788, 788, 788, 788, 788, 788, // 0xC0
  788, 788, 788, 788, 788, 788, 788, 788, // 0xC8
  788, 788, 788, 788, 894, 838, 1016, 458, // 0xD0
  748, 924, 748, 918, 927, 928, 928, 834, // 0xD8
  873, 828, 924, 924, 917, 930, 931, 463, // 0xE0
  883, 836, 836, 867, 867, 696, 696, 874, // 0xE8
  0, 874, 760, 946, 771, 865, 771, 888, // 0xF0
  967, 888, 831, 873, 927, 970, 918, 0, // 0xF8
];
