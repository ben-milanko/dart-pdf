// Coalesces VPR1 text ops into GDI text calls.
//
// To keep substituted-font text where the PDF put it, the encoder writes
// printable ASCII as one 0x20 op per glyph, each at its own pen origin. Drawn
// one TextOutW per op, a text-heavy page costs one GDI record per character in
// the spool file. Consecutive single-glyph ops in the same font and colour on
// the same horizontal baseline, moving forward, are instead gathered into one
// run whose per-glyph advances (ExtTextOutW's lpDx) are the distances between
// the rounded origins. Each glyph therefore lands on exactly the device pixel
// its own TextOutW would have used.
//
// Host-portable (no Windows headers) so it is unit tested on any compiler:
// test/text_run_batch_test.cpp.

#ifndef DART_PDF_PRINTING_TEXT_RUN_BATCH_H_
#define DART_PDF_PRINTING_TEXT_RUN_BATCH_H_

#include <cmath>
#include <cstddef>
#include <cstdint>
#include <cstring>
#include <string>
#include <vector>

// One GDI text call: |text| drawn from (x, y) in |style| and |color|. |dx|
// holds one advance per glyph when the run was gathered from positioned ops,
// and is empty when GDI's own advances apply (a single op drawn as is).
struct TextRun {
  std::vector<uint8_t> style;  // the font's identity, compared bytewise
  uint32_t color = 0;
  long x = 0;
  long y = 0;
  std::wstring text;
  std::vector<int> dx;
};

class TextRunBatcher {
 public:
  // Longest run gathered into one call; some printer drivers mishandle very
  // long ExtTextOut strings.
  static constexpr size_t kMaxGlyphs = 4096;

  // Adds one text op at device origin (x, y). |style| identifies the font
  // (the replayer passes its LOGFONTW). Only a single glyph on an unrotated
  // baseline can join a run; anything else is emitted on its own. Calls
  // |emit| with every run this completes.
  template <typename Emit>
  void Add(const void* style, size_t style_size, uint32_t color, double x,
           double y, bool horizontal, const wchar_t* text, size_t length,
           Emit&& emit) {
    if (length == 0) return;
    const long rx = std::lround(x);
    const long ry = std::lround(y);
    const bool joinable = horizontal && length == 1;
    if (!Joins(style, style_size, color, rx, ry, joinable)) Flush(emit);
    if (pending_.text.empty()) {
      const uint8_t* bytes = static_cast<const uint8_t*>(style);
      pending_.style.assign(bytes, bytes + style_size);
      pending_.color = color;
      pending_.x = rx;
      pending_.y = ry;
      pending_.text.assign(text, length);
      pending_.dx.clear();
      last_x_ = rx;
      batchable_ = joinable;
      if (!joinable) Flush(emit);
      return;
    }
    pending_.dx.push_back(static_cast<int>(rx - last_x_));
    pending_.text.push_back(text[0]);
    last_x_ = rx;
  }

  // Emits the run being gathered, if any. Call before any op that is not
  // text (draw order, clips and saved DC state must stay as recorded) and at
  // the end of the page.
  template <typename Emit>
  void Flush(Emit&& emit) {
    if (pending_.text.empty()) return;
    if (batchable_ && pending_.text.size() > 1) {
      pending_.dx.push_back(0);  // the last glyph advances nowhere
    } else {
      pending_.dx.clear();  // one glyph, or one op as recorded
    }
    emit(static_cast<const TextRun&>(pending_));
    pending_.text.clear();
    pending_.dx.clear();
  }

  bool empty() const { return pending_.text.empty(); }

 private:
  bool Joins(const void* style, size_t style_size, uint32_t color, long x,
             long y, bool joinable) const {
    return joinable && batchable_ && !pending_.text.empty() &&
           pending_.text.size() < kMaxGlyphs && color == pending_.color &&
           y == pending_.y && x >= last_x_ &&
           style_size == pending_.style.size() &&
           std::memcmp(style, pending_.style.data(), style_size) == 0;
  }

  TextRun pending_;
  long last_x_ = 0;
  bool batchable_ = false;
};

#endif  // DART_PDF_PRINTING_TEXT_RUN_BATCH_H_
