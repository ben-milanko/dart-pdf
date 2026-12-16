#include "../text_run_batch.h"

#include <cassert>
#include <cstdint>
#include <string>
#include <vector>

namespace {

struct Style {
  int height;
  int weight;
};

struct Recorder {
  std::vector<TextRun> runs;
  void operator()(const TextRun& run) { runs.push_back(run); }
};

// Where each glyph of |run| lands, as ExtTextOutW places it.
std::vector<long> GlyphXs(const TextRun& run) {
  std::vector<long> xs;
  long x = run.x;
  for (size_t i = 0; i < run.text.size(); ++i) {
    xs.push_back(x);
    if (!run.dx.empty()) x += run.dx[i];
  }
  return xs;
}

void Add(TextRunBatcher& b, Recorder& out, const Style& s, uint32_t color,
         double x, double y, const wchar_t* text, bool horizontal = true) {
  b.Add(&s, sizeof(s), color, x, y, horizontal, text,
        std::wstring(text).size(), out);
}

}  // namespace

int main() {
  const Style regular{-40, 400};
  const Style bold{-40, 700};

  // A word of positioned glyphs (the space omitted by the encoder) becomes
  // one run whose glyphs land exactly on each op's rounded origin.
  {
    TextRunBatcher b;
    Recorder out;
    const double xs[] = {100.4, 121.6, 140.5, 190.2};
    const wchar_t* glyphs[] = {L"H", L"i", L"!", L"x"};
    for (int i = 0; i < 4; ++i) Add(b, out, regular, 7, xs[i], 300.2, glyphs[i]);
    assert(out.runs.empty());
    b.Flush(out);
    assert(out.runs.size() == 1);
    const TextRun& run = out.runs[0];
    assert(run.text == L"Hi!x");
    assert(run.y == 300);
    assert(run.dx.size() == 4 && run.dx.back() == 0);
    const std::vector<long> want = {100, 122, 141, 190};  // lround each
    assert(GlyphXs(run) == want);
    assert(b.empty());
  }

  // A change of font, colour or baseline, a step backwards, a rotated op and
  // a multi-glyph op each start a new run; a multi-glyph op keeps GDI's own
  // advances.
  {
    TextRunBatcher b;
    Recorder out;
    Add(b, out, regular, 1, 10, 50, L"a");
    Add(b, out, regular, 1, 20, 50, L"b");
    Add(b, out, bold, 1, 30, 50, L"c");      // font
    Add(b, out, bold, 2, 40, 50, L"d");      // colour
    Add(b, out, bold, 2, 50, 62, L"e");      // next line
    Add(b, out, bold, 2, 45, 62, L"f");      // backwards
    Add(b, out, bold, 2, 60, 62, L"g", false);  // rotated
    Add(b, out, bold, 2, 70, 62, L"hello");  // a whole run
    Add(b, out, bold, 2, 90, 62, L"i");
    b.Flush(out);
    std::vector<std::wstring> texts;
    for (const TextRun& run : out.runs) texts.push_back(run.text);
    const std::vector<std::wstring> want = {L"ab", L"c",     L"d", L"e",
                                            L"f",  L"g",     L"hello",
                                            L"i"};
    assert(texts == want);
    assert(out.runs[0].dx.size() == 2);
    for (size_t i = 1; i < out.runs.size(); ++i) {
      assert(out.runs[i].dx.empty());
    }
  }

  // Sub-pixel differences in y that round to the same row still join.
  {
    TextRunBatcher b;
    Recorder out;
    Add(b, out, regular, 0, 0, 99.6, L"p");
    Add(b, out, regular, 0, 9, 100.4, L"q");
    b.Flush(out);
    assert(out.runs.size() == 1 && out.runs[0].text == L"pq");
  }

  // Runs are capped so one call never carries a whole page.
  {
    TextRunBatcher b;
    Recorder out;
    for (size_t i = 0; i < TextRunBatcher::kMaxGlyphs + 3; ++i) {
      Add(b, out, regular, 0, static_cast<double>(i) * 10, 0, L"z");
    }
    b.Flush(out);
    assert(out.runs.size() == 2);
    assert(out.runs[0].text.size() == TextRunBatcher::kMaxGlyphs);
    assert(out.runs[1].text.size() == 3);
    assert(out.runs[1].x == static_cast<long>(TextRunBatcher::kMaxGlyphs) * 10);
  }

  // Flushing with nothing gathered emits nothing.
  {
    TextRunBatcher b;
    Recorder out;
    b.Flush(out);
    assert(out.runs.empty());
  }
  return 0;
}
