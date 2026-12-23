# Strict real output: no NaN, Infinity or exponents in written PDFs

The two number formatters that put doubles into PDF bytes,
`CosSerializer.formatReal` (pdf_cos, every `CosReal` in a COS object) and
`ContentWriter.fmt` (pdf_document, every content-stream operand the editor
authors), didn't check that a value was finite. A NaN or infinity from
upstream maths (a zero-size annotation rect divided into a scale, a
degenerate matrix inverse) went into the file as the token `NaN` or
`Infinity`. Neither is a PDF number (ISO 32000 §7.3.3 allows an optional
sign, digits and one period), so Acrobat may refuse to render or print the
object and other readers do whatever they like with it. `formatRealExact`
already guarded against this, but by throwing `ArgumentError`, so a lossless
save of a file with a bad value crashed instead.

## Policy: clamp, don't throw

- **NaN → `0`**, **±Infinity → ±32767**, applied identically by
  `formatReal`, `formatRealExact` and `ContentWriter.fmt`. 32767 is the
  conservative real limit in the PDF 1.4 implementation limits (Annex C),
  a value every reader accepts, and well off any page (Acrobat caps a page at
  14400 units). The constant is `CosSerializer.infinityLimit`;
  `CosSerializer.finiteReal(v)` applies the same mapping to a double for
  code that rounds or converts before it reaches a formatter.
- **Finite values are never clamped.** Coordinates past 32767 are
  legitimate (big CAD sheets, `/UserUnit` posters), so only the
  non-finite values are mapped.
- **Not a debug-mode throw.** Non-finite output is almost always seeded by a
  broken input file (a zero-area `/Rect`, a singular `/Matrix`). Throwing,
  even only under asserts, would make debug builds and every test run
  choke on real-world files the release build handles. That breaks "lenient
  on input". The writer's job is "strict on output": the bytes it writes
  are always valid. `formatRealExact` moved from throwing to the same clamp.
- **`-0` is never written.** `-0.0` and tiny negatives that round to zero
  (`-0.0000001` → `-0.000000`) now write as `0`/`0.0`.

## Two more invalid spellings fixed on the way

- **Exponents at 1e21 and above.** Dart's `toStringAsFixed` switches to
  exponent notation at 1e21, so `formatReal(1e21)` and `fmt(1e21)` wrote
  `1e+21`. Large integral values now go through `BigInt.from(v)`.
- **Large integral reals written as integer tokens.** `formatReal` wrote
  `1e20` as `100000000000000000000` (no period). That's an *integer* token,
  past Annex C's 2^31 - 1 integer limit, and our own lexer throws on any
  integer past int64 ("malformed number"), so it never round-tripped. Both
  writers now append `.0` to an integral value at or above their integer
  cutoff (1e15 for `formatReal`, 1e9 for `fmt`), keeping it a real token.
  The test in `serializer_test.dart` only checked for "no `e`", so it
  missed this.

Hot paths stay branch-for-branch: the integral test that already ran first
also catches ±Infinity (NaN fails `v == v.roundToDouble()`), so the infinity
check sits behind the existing `abs() < 1e15` / `abs() < 1e9` miss, and NaN
costs one `isNaN` on the fractional path. `fmt` also lost its per-call
`RegExp` (it now trims zeros by code unit like `formatReal`), which makes it
faster than before; see the numbers below.

## Other writers routed through the guarded formatters

Audited `packages/*/lib` for doubles turned into PDF bytes
(`toStringAsFixed`, `toString()`, raw interpolation into operators):

- `vector_snapshot.dart` `_fmtNum` wrote non-integral matrix entries with
  `v.toString()`, which is **exponent notation below 1e-6** (`1e-7`), and
  threw on an infinity (`toInt`). Now
  `CosSerializer.formatRealExact` (full precision, as before), the same shape
  as `compressor_line_art.dart`'s `_number` and `plot_tiles.dart`'s
  `_tileNumber`. Those two already went through `formatRealExact` and are
  covered by its change.
- `numberObject` (`content_run_rewriter.dart`) and the identical private
  `_numberObject`s in `content_editor.dart` and `type0_font.dart` round
  through `toStringAsFixed(3)` and then built `CosInteger(rounded.toInt())`.
  For an infinity that **threw `UnsupportedError`** mid-edit. They now
  round `CosSerializer.finiteReal(value)`.
- `form_styling.dart` `_formatDaNumber` (/DA strings), `page_resize.dart`'s
  local six-decimal `f` and `xfdf_codec.dart`'s `_formatNumber` were
  hand-rolled copies of `fmt` with different precisions. `fmt` gained an
  optional `decimals` parameter (default 3) and all three now call it.
- Left alone: debug/log strings (`perf.dart`, `backend_native.dart`),
  UI labels, `measure.dart`/`takeoff.dart` (measurement labels that end up
  inside PDF *text strings*, where `NaN` reads badly but is valid syntax),
  and `pdf_test_fixtures` generators (test inputs, deliberately raw).

## Tests

- `pdf_cos/test/serializer_test.dart` group "non-finite reals": NaN,
  ±Infinity, -0.0 through `formatReal`, `formatRealExact` and `serialize`
  (both precision modes); large integrals; every spelling matches the §7.3.3
  grammar and reparses through `CosParser`; a `/Rect` holding NaN/±Inf
  round-trips.
- `pdf_document/test/content_writer_test.dart` (new): the same cases for
  `ContentWriter.fmt` at 3 and 6 places, a `cm` built from a 0-width scale
  parsed back by `ContentStreamParser`, and `numberObject` no longer throwing.

## Performance

- **Formatter micro-A/B** (old body copied beside the new one, same
  process, 200k values (half integral, half fractional), 25 interleaved
  rounds, median): `formatReal` 156.9 → 156.0 ns/call (noise), `fmt`
  440.6 → 126.7 ns/call (3.5x faster, from dropping the `RegExp`).
- **`tool/perf.sh diff HEAD save-incremental`** (Ghent suite, 54 files,
  4 interleaved runs): saveMs 0.996x, openMs 1.002x, peakRss 1.000x,
  VERDICT OK; p95SaveMs 2.69 vs the 100 ms budget.
