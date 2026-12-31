# dart-pdf - pure-Dart PDF renderer & editor

Monorepo using **pub workspaces** (root `pubspec.yaml` lists members under
`packages/`). Flutter is managed with **fvm** (see `.fvmrc`); use
`fvm flutter` / `fvm dart`, or the binaries in `~/fvm/versions/3.50.4/bin/`.

## Commands

- `fvm flutter pub get` (at repo root - resolves every workspace package)
- `fvm dart tool/format.dart <files...>` (format changed files; do not invoke
  `dart format` directly because a fresh worktree has no package config yet)
- `fvm dart analyze` (at root)
- `cd packages/<pkg> && fvm dart test` (pure-Dart packages)
- `cd packages/dart_pdf_editor && fvm flutter test`

## This repository is public

Write pull requests, issues, commits, comments, code and docs for a stranger.
Leave out anything a stranger has no use for or that is not ours to publish:

- business matters: growth and download numbers, store review status, billing,
  launch and marketing plans;
- other people's documents: the names, contents or pictures of customer or
  third-party files, and the companies they came from. Describe the shape
  instead ("a 291-page mixed-size report") and use made-up text in tests;
- private set-up: machine names, accounts, local paths, session links, and
  other products of the maintainer;
- what the maintainer said, was asked or has to decide. State the decision and
  its reason, not the conversation.

Put those in your report to the maintainer instead.

## Performance tooling

`tool/perf.sh` is the front door (sweep/render/web/compare-pdfium/gate/dce/
diff/report). The zero-overhead instrumentation core is `PdfPerf`
(`package:pdf_cos/perf.dart`, NOT exported from pdf_cos.dart): enum-indexed
phases/counters, off by default (one branch when compiled in;
`--dart-define=PDF_PERF=false` tree-shakes it — CI-verified by
`tool/check_perf_dce.sh`). `PdfPerfLog.enabled = true` lights up the whole
stack. Never allocate a Stopwatch in lib/ code - use
`PdfPerf.begin()/end()`. Results use the envelope schema
(`tool/perf/SCHEMA.md`); scenarios in `tool/perf/scenarios.json`; perf
budget targets in `tool/perf/targets.json`. Per-PR CI runs the
deterministic counter gate (`tool/perf.sh gate`, baseline
`tool/perf/baselines/counters.json` — re-baseline deliberately with
`--update-baseline`) and `perf_gate_test.dart`/`render_trace_gate_test.dart`.
Nightly trends + dashboard live on the orphan `perf-data` branch
(perf-nightly.yml). The nightly ratio-checks HEAD against the previous
nightly (red once per step; history + a verdict line are appended even on a
red night; re-run a red night to re-check it), weekly also against
`tool/perf/baselines/nightly-accepted.sha` (bump it only in a reviewed PR,
like `--update-baseline`), and judges the flutter-render suites night over
night (`tool/perf/render_trend.dart`); see
doc/dev-log/2026-09-26-perf-nightly-ratchet.md.
A/B a change: `tool/perf.sh diff <ref> [scenario]`.
NEVER edit sources or run builds while a sweep/loop is measuring. See
doc/dev-log/2026-07-18-perf-tooling-suite.md.

**For any change that could affect performance** (interpreter, render
pipeline, font/text, image decode, worker offload, editing/annotation,
search, memory), measure it — don't eyeball it. Use the real-Chrome
harness: `tool/perf.sh web <scenario>` for a single run and
`tool/perf.sh webdiff <ref> <scenario>` for a one-command A/B vs a git
ref (per-metric median deltas, gated on a threshold). Scenarios (scroll/
open/search/edit) live in `app/tool/perf/scenarios.json`; add one for the
workload your change touches if none fits (harness method + JSON entry —
no driver change, see `app/tool/perf/README.md`). VM-layer changes still
A/B through `tool/perf.sh diff`; the web harness catches dart2js-only and
render/memory effects the NullDevice VM sweep can't. Image-codec changes do
have a VM window: a scenario can opt into the `decodeImages` measure
(`"measures"` in scenarios.json), which times `decodePdfImagePixels` over
every image the pages draw and reports `decodeMs`.

## Layering rules (strict)

`pdf_cos` ← `pdf_document` ← `pdf_graphics` ← `dart_pdf_editor`

- `dart:ui` and Flutter imports are **only** allowed in `dart_pdf_editor`.
  Everything else must run on the Dart VM (server/CLI/tests) and on the web.
- Material/Cupertino come from `material_ui`/`cupertino_ui` everywhere (app
  and example too). Only `dart_pdf_editor`'s `lib/src/legacy/` may import
  `package:flutter/material.dart` or `cupertino.dart` (the legacy-host bridge,
  compiled out with `-DPDF_LEGACY_MATERIAL_BRIDGE=false`); the
  `migrate_design_widgets` lint is an error elsewhere.
- `dart:io` is not allowed anywhere in `lib/` (web support); use
  `package:archive` for compression.
- `pdf_cos` knows nothing about pages or rendering - only the COS object
  model, syntax, filters, xref, and (de)serialization.

## Design conventions

- Parsers are lenient on input (real-world PDFs are broken: wrong /Length,
  missing endobj, junk before header) and strict on output.
- Streams stay as raw byte views (`Uint8List.sublistView`) until decoded;
  objects load lazily through the xref.
- `CosDictionary` is keyed by `String` (name without the slash).
- Test fixtures are built programmatically in `test/fixtures.dart` so byte
  offsets are always correct - don't hand-edit offsets.
- Read pixels back from an engine-decoded `ui.Image` (codec,
  `decodeImageFromPixels`) with `readImagePixels` (`image_readback.dart`),
  never `toByteData` directly: Impeller GLES reads IO-owned images back on
  the IO thread, which crashed Windows GPU drivers (#1353). Page rasters
  from `Picture.toImage` are raster-owned and need no copy.

## Test corpus

`corpus/` (git-ignored, ~50 real-world PDFs) plus the checked-in
`test_corpora/ghent/` (Ghent PDF Output Suite, render baselines) and
`test_corpora/pdfjs/` suites validate parser and rendering changes.
For the commands (parse/render sweeps, baseline accept via GHENT_UPDATE,
visual galleries, PDF.js pixel compare), invoke the `corpus-tests` skill
(`.claude/skills/corpus-tests/SKILL.md`).

## Roadmap context

See README.md. The pipeline through the viewer is done: interpreter, font
engine, Flutter rendering, text selection/search, annotation appearance
rendering, and encryption both ways (RC4/AES-128/AES-256 decryption;
encrypt-on-write re-encrypts changed objects on save -
`StandardSecurityHandler.encryptObjectGraph` (the graph walk + exempt
policy live on the handler, shared with the loader's `decryptObjectGraph`);
encrypted files sign in place: a signature dictionary's /Contents is the one
string exempt both ways (`StandardSecurityHandler.isSignatureContents`,
§7.6.1), so the placeholder is patched after the rest of the revision is
encrypted; PAdES's follow-on revisions reopen via `PdfDocument.openAppended`,
which reuses the authenticated keys. See
doc/dev-log/2026-09-23-sign-encrypted-pdfs.md). Annotation authoring is in:
`PdfEditor` creates highlights/ink/shapes/free text/notes/stamps with
generated appearance streams (`annotation_editor.dart`) and can flatten
them into page content. A template stamp records its design - unresolved,
so `{{date}}` stays live - as private metadata (`DartPdfStampTemplate` →
`PdfAnnotation.stampTemplate`, skipped past
`maxStampTemplateMetadataBytes`), which is how the editor's right-click
"Save to stamps" (`customStampOf` / `saveSelectedAsCustomStamp`) puts a
placed stamp back into the collection; see
doc/dev-log/2026-08-06-save-stamp-from-page.md. Annotation geometry is
**not confined to the crop box**: a point the user picked is authoritative,
so placements, drags, resizes and paste-at-a-point commit off the page edge
and the renderer's page clip trims them. The only tethered placement is the
point-less paste cascade (`PdfEditingController._tetherShift` /
`pageTether`, which keeps 24pt on the paper so repeats can't march copies
out of sight); auto-sizing still caps a stamp/image/signature at 90% of the
page, which is a size rule, not a boundary one. The off-page half is
grabbable too: `PdfEditingReach` (`editing_reach.dart`, wrapped immediately
outside the item's `FractionallySizedBox` - the outermost box that would
refuse a margin position) routes those presses into the page at its nearest
inside point, which is sound because hit testing only picks the target while
`PointerEvent.localPosition` still comes from the true position. It claims
only presses on the selection (`selectionGrabAt` + `_selectionGrabMargin`),
never the whole margin - the canvas stays the touch-scroll gesture's, and
`_touchPanEnabledAt` draws the same line. Starting a *new* annotation still
has to happen on the page. See
doc/dev-log/2026-08-20-annotations-past-the-page-edge.md. AcroForm support is in: `PdfAcroForm`/`PdfFormField`
model (`form.dart`) plus filling with regenerated appearances
(`form_editor.dart` - text/checkbox/radio/choice, auto-size, quadding).
Acrobat data exchange is in: `PdfFormData` (FDF/XFDF fields + comments,
`form_data_exchange.dart` + `fdf_codec.dart`/`xfdf_codec.dart`) and
`PdfXdpPackage` (`xdp_codec.dart`); comments upsert by /NM and get
generated appearances when the file has none. See
doc/dev-log/2026-10-28-fdf-xfdf-xdp-exchange.md.
Page manipulation is in (`page_editor.dart`): reorder/move/remove flatten
the page tree (materializing inherited attributes), `appendPagesFrom`
deep-copies pages across documents, `extractPages` splits into a fresh
file via `CosDocumentBuilder` (pdf_cos's from-scratch writer).
`resizePages` (`page_resize.dart`) changes paper size as displayed -
scale-to-fit or keep-size, content wrapped in `q cm … Q` (never rewritten),
annotations mapped; the strip's right-click "Resize page…" drives it via
`showPdfPageResizeDialog`. `PdfPageArrangement` (`page_arrange.dart`:
reverse / interleave halves / interleave with the second half reversed /
separate odd-even) rearranges a set of pages **in the slots they occupy**
via `PdfEditor.arrangePages`; the strip's "Reorder pages…" opens
`showPdfPageArrangeDialog` (scope + live preview) - see
doc/dev-log/2026-12-03-reorder-pages-tool.md. `flattenPages` (form_admin.dart) bakes one
set of pages' annotations + form widgets (a field also shown on another page
stays live there), on the strip menu as "Flatten pages"; that menu lives in
`editing_thumbnail_menu.dart`, in divider-separated groups.
Digital signatures are in: `PdfSignature.of(doc)` + `validate()`
(`signature.dart`; CMS/X.509/RSA/ECDSA primitives live in
`pdf_cos/src/crypto/` - asn1, rsa, ecdsa, cms) and `PdfEditor.saveSigned`
(`signature_editor.dart`, adbe.pkcs7.detached with ByteRange patching).
The enterprise tier - PAdES B-B/B-T/B-LT/B-LTA, RFC 3161 timestamps, the
/DSS+/VRI Document Security Store, and Certify/DocMDP - is in
`PdfEditor.saveSignedPades` (`pades_editor.dart`, async; TSA/OCSP/CRL
transports injected via `pades.dart`'s `PdfTimestampClient`/
`PdfRevocationClient`, no `dart:io`); crypto in `pdf_cos/src/crypto/`
tsp/ocsp/crl + cms ESS/timestamp helpers (KATs vs OpenSSL in
`pkix_test.dart`, fixtures from `tool/gen_pkix_fixtures.sh`). validate()
reports `padesLevel`, `timestamp`, and per-certificate `revocation` from the
/DSS; `validateOnline(revocationClient:)` adds live OCSP-then-CRL checks of the
signer + intermediates (`revocation.dart`: full CertID match, authorized
delegated responders, freshness; a revoked cert untrusts the chain unless a
verified timestamp predates the revocation; `pdfOnlineRevocationClient` wraps
a host HTTP fetch with nonce checks). Roots stay opt-in and uncommitted:
`package:pdf_document/trust_lists.dart` fetches + XMLDSig-verifies the EU
trusted lists (pinned LOTL signers, NextUpdate enforced) and fetches or loads
Adobe's AATL (`fetchAatl`, Adobe Root CA G2 pin, 1-year `PdfAatl.maxAge`;
never bundled); the app wires the EU list + revocation off-web by default and
the AATL as a one-click opt-in (Settings switch or the panel's
`PdfEditingController.signatureTrustAction`, weekly re-check, cache deleted
when turned off - `app/lib/signature_trust.dart`); `PdfTrustStore.sourceOf`
names the list an anchor came from. See
doc/dev-log/2026-09-23-trust-lists-and-revocation.md and
doc/dev-log/2026-09-24-aatl-one-click.md. pyHanko 0.35 judges our
B-LTA output VALID + LTV-enabled offline
(`pdf_document/tool/emit_pades_ltv.dart`, `--encrypted=N` for an encrypted
source). See doc/dev-log.md. Test signer identity in
`pdf_test_fixtures/src/signer_identity.dart`; LTV CA/leaf/TSA + revocation
fixtures in `pkix_ltv.dart`, the in-process TSA in `test_tsa.dart`, and a
root/intermediate/signer PKI minting OCSP responses + CRLs on demand in
`test_revocation.dart`.
One-tap self-signed identities are in: `EcPrivateKey.generate` + RFC 6979
`ecdsaSign` + `buildSelfSignedCertificate` (pdf_cos - P-256 keygen and an
X.509 v3 builder, KAT'd against RFC 6979 vectors) feed
`PdfSigningIdentity.generate` (`signing_identity.dart`, with `toPem`/
`fromPem` persistence) and `PdfEditor.saveSelfSigned` /
`saveSignedEcdsa` / `saveSelfSignedPades` (ECDSA CMS via
`cmsSignDetachedEcdsa`). A self-signed cert reads as "signed, validity
unknown" outside our own `PdfTrustStore`; pair with a default TSA
(`PdfDefaultTimestampAuthority`) B-T for trusted time. Org-CA mode is in:
`buildCaCertificate` + `issueCertificate` (pdf_cos) feed
`PdfSigningIdentity.generateCa` + `ca.issue(...)` - members chain to a
shared CA and validate via `PdfTrustStore.trusting([caDer])`. Flutter key
storage + the "Create signing identity" UI are in dart_pdf_editor
(`PdfIdentityStore`/`InMemoryIdentityStore`; `CreateSigningIdentityForm` /
`showCreateSigningIdentityDialog`). The flutter_secure_storage backends
(`SecureIdentityStore`, `SecureFormSecretStore`) are in the opt-in companion
`dart_pdf_editor_secure_storage`, so a view-only app never links libsecret on
Linux; dart_pdf_editor itself must not depend on flutter_secure_storage (CI's
fresh-host Linux print job builds without libsecret). See
doc/dev-log/2026-12-02-optional-secure-storage.md. Sigstore/Fulcio keyless (Tier 3) is in
`fulcio.dart` (pdf_document): `fulcioSigningIdentity({oidcToken, transport})`
mints an ephemeral P-256 key, proves possession (`fulcioProofOfPossession` =
ECDSA over `sha256(subject)`), POSTs the Fulcio v2 `signingCert` request
(`buildFulcioSigningRequest` + `parseFulcioCertificateChain`, transport
injected like the TSA - `PdfFulcioTransport`/`PdfFulcioAuthority`) and wraps
the short-lived chain in a `PdfSigningIdentity` to sign B-T. `pdf_cos` gained
`ecSubjectPublicKeyInfo` + `pemEncode`; in-process fake Fulcio in
`pdf_test_fixtures` (`test_fulcio.dart`, verifies the proof, issues from a test
CA). Remote signing through the Cloud Signature Consortium API is in the library
(`csc.dart`: `PdfCscClient` v1/v2, `cscRemoteSigner`, OAuth URL/token
helpers; host-injected `PdfCscTransport`/`PdfCscAuthorizer`) on top of the
generic `PdfRemoteSigner` + `PdfEditor.saveSignedPadesRemote` (the returned
value is verified against the signer certificate before writing; raw
ECDSA is re-encoded; RSASSA-PSS via `rsaSignPss`/`rsaPssSignatureAlgorithm`).
Fake service: `TestCscService` in pdf_test_fixtures. Editor/app wiring is
not done yet - see doc/dev-log/2026-10-28-csc-remote-signing.md.
The tiers (self-signed, org CA, timestamps, keyless, Actalis import, CSC) are
written up in `doc/signing-identities.md`. #322 is complete. Keyless is wired
into the app's Digitally sign dialog and **on by default off-web**:
`app/lib/keyless_signing.dart` (`fulcioHttpTransport`, DigiCert
`defaultTimestampClient`, `keylessSigningIdentity`) +
`PdfEditingController.addKeylessSignature` (B-T). Sign-in uses Sigstore's
**public** OAuth broker (`oidc_signin.dart`/`oidc_pkce.dart` - Dex at
oauth2.sigstore.dev, client `sigstore`, PKCE + loopback, like cosign), so no
OAuth registration is needed; `EditorScreen.oidcTokenProvider` is the injected
seam (`app.dart` wires it off-web; null hides the option, or pass your own for a
custom IdP). Loopback needs `dart:io`, so web gets a stub via conditional
import.
Content editing is in: `PdfEditor.stampPage` (text/shapes/JPEG via
`PdfStamp`), `PdfPageElements.of` + `PdfEditor.deleteElements` (element
enumeration with approximate bounds, stream rewriting),
`PdfEditor.moveElements` (repositioning: the drawing is left byte-identical
and only the space it draws in shifts, so scale/rotation/skew survive -
paths/images/forms/inline images/shadings get bracketed with `q`/`cm`...`Q`,
a text run gets a `Tm` in front and a restoring `Tm` (plus a kern-only `TJ`
replaying its advance) behind so the rest of the line and every later
`Td`/`T*` hold; `translationUnder` is the `ctm x T x ctm-1` conversion.
Refused for a path that also clips and for size-0 text. Element ids survive
a move - the splices are transform operators, and a kern-only `TJ` is no
longer listed as an element), and
`PdfEditor.replaceText` (matches across a line's shown
strings and consecutive Tj/TJ runs, with width-compensated re-measurement
from the font's /Widths so following text holds position; composite
/Type0 runs are handled too for the Identity-H/CIDFontType2/Identity-
CIDToGIDMap shape - the composite font model is `Type0Font`
(`type0_font.dart`): `Type0Font.decode` (lenient, for extraction) and
`Type0Font.forEditing` (strict eligibility gate as its construction
contract) both read text from /ToUnicode + widths from /W in one place;
editing re-encodes replacements through the embedded font's own cmap so
any glyph the program carries can be typed, and merges new glyphs'
advances + Unicode into the descendant /W and /ToUnicode via
`commitFontDict`. `content_editor_type0.dart`'s `_Type0RunEditor` is the
thin editor-side wiring (fallback page-resource allocation, updater
marking). When the document font can't draw a character - a subsetted
font dropped it - `replaceText(fallbackFonts:)` embeds a style-matched
bundled fallback as a new page /Font resource and emits that replacement
between Tf switches (the editor passes the DejaVu trio via
`loadFallbackFonts()`); within-line only - CFF/non-Identity Type0 still
out) - all in `content_editor.dart`/`content_elements.dart`. The
flatten→match→splice→kern→coalesce run-rewrite engine is shared:
`TextRunRewriter` + `RunCodec` (`content_run_rewriter.dart`, a
document-free standalone lib so the kern/coalescing math is unit-testable
against a fake codec), with simple / styled / Type0 / Type0-fallback
codecs. `PdfPageElements` decodes Type0 runs through `Type0Font` so
`element.text` is real Unicode (what the content-edit UI shows and passes
as `find`). The content-stream tokenizer (`ContentStreamParser`) now
lives in pdf_cos.
Paragraph-level reflow is in: `PdfEditor.reflowText` (`content_reflow.dart`)
re-wraps a whole detected paragraph when the replacement changes its line
count and cascades the following lines through the content stream's own
relative breaks - single-column, left-aligned, simple + Identity-H Type0
fonts; multi-column/justified/first-line-indent/`'`/`"`/vertical out (see
[doc/dev-log.md](doc/dev-log.md)).
Damaged images: Acrobat displays an image whose compressed data is broken but
refuses to *print* the whole file ("The document could not be printed").
`PdfEditor.repairDamagedImages` (`image_repair.dart`) rewrites such images as
Flate from the lenient decoder's pixels - CCITT today, via
`CcittDecoder.damaged`/`decodedRows`; hosts run it before export. Adobe's
print path is reproducible on Linux with Adobe Reader 9
(`xvfb-run acroread -toPostScript`); see
doc/dev-log/2026-12-20-repair-damaged-images-for-print.md.
The roadmap is complete. Polish landed since: LZW/RunLength filters, xref recovery
(`CosDocument.open` falls back to scanning for `N G obj` when the xref
chain is broken), type 4 PostScript calculator functions, /Count-based
page lookup with full-walk fallback, gradient /Extend semantics, JPEG
/Decode + color-key masks, and /Rotate folded into `PdfPageGeometry`
(selection, highlights, overlays, and hit-testing are rotation-aware;
the geometry mirrors the renderer's canvas transform).
The big-gap batch landed next, all KAT-validated against reference
codecs: encrypt-on-write (`StandardSecurityHandler.encryptObjectGraph`),
trust-store chain validation
(`verifyCertificateChain` in pdf_cos cms.dart, `PdfTrustStore` +
`validate(trustStore:)` in pdf_document), mesh shadings 4-7
(`PdfMeshParser`/`PdfMesh`, device `fillMesh`, drawVertices in
dart_pdf_editor), CCITT G3/G4 (`CcittDecoder`, KAT vs libtiff), JBIG2
embedded profile (`Jbig2Decoder` + shared `MqDecoder` in
filters/mq.dart, KAT vs jbig2enc/jbig2dec), JPEG 2000 (`JpxDecoder`,
lossless bit-perfect vs OpenJPEG, lossy ±1), deep-zoom detail patch
(`PdfPageView` renders the visible slice past the raster caps;
`rasterizeRegion`), and real ICC (`IccProfile` in pdf_graphics -
gray TRC, matrix/TRC, mft1/mft2/mAB LUTs, validated vs littleCMS;
wired into sc/scn and image decoding). RSASSA-PSS verification is in
(`rsaVerifyPss` in pdf_cos rsa.dart - MGF1 + EMSA-PSS with salt-length
recovery, KAT vs OpenSSL; PSS-params parsing and dispatch in cms.dart's
`cmsVerify` and `X509Certificate.isSignedBy`). Overprint (/OP, /op, /OPM;
§8.6.7) is faithful and subtractive: state parses into the graphics state,
and the interpreter resolves the composite in a real CMYK/spot **colorant
buffer** before any device sees it (`PdfOverprintCompositor` +
`PdfColorants`/`PdfInkColorants` + `raster/colorant_raster.dart`, all pure
Dart in pdf_graphics, so VM/worker/web and the canvas/strip devices agree by
construction). `PdfColorSpace.inkColorants` is the colorant reading
(DeviceGray/DeviceCMYK → process, Separation/DeviceN → the colorants they
name, everything else null); the buffer is built only for a page whose
ExtGStates declare `/OP` or `/op`, and `PdfInterpreter.debugResolveOverprint`
is the kill switch. A resolved draw reaches the device with its overprint
flag **cleared**; where the buffer declines (images, shadings, groups,
translucent paint, ICC/RGB colour) `CanvasPdfDevice`'s `darken` stand-in
still applies. GWG030 is pixel-enforced with all 12 patches uniform - see
doc/dev-log/2026-07-25-overprint-colorant-buffer.md. Remaining gaps: image
overprint (decoded pixels carry no colorant reading, so GWG031 and the image
halves of GWG190/191/192 stay tolerated Ghent deviations); JPX subsampling +
PCRL/CPRL, rendering intents/BPC in ICC.
The decoded-image cache budget (`PdfImageCache.maxBytes`, settable) is
platform-aware: `pdfDefaultImageCacheBytes()` in performance_policy.dart -
desktop 256 MB, mobile/web 128 MB, 64 MB on a <=2 GB browser device
(`navigator.deviceMemory`, web-only and secure-context-only, via the
performance_memory.dart conditional export). The numbers are measured, not
guessed - see doc/dev-log/2026-07-16-image-cache-budget.md and
`test/benchmark_image_cache_budget_test.dart`; re-run it before changing
them. `didHaveMemoryPressure` on the viewer clears the image + preview
caches.
An optional **persistent tier for exact full-resolution page rasters** is in
(`PdfRasterCache(fullRasters:)`, host opt-in): a separate `PdfDiskCache` with
its own namespace and byte budget, so page rasters can never evict the small
preview/thumbnail tier. Keyed by document + `fullRasterVersion` + page +
content revision + physical WxH + rotation + paper colour + annotations, with
a `PRAS` header so corruption is a miss. Stores are queued clones drained
behind `PdfPagePreviewCache.deferBackgroundIo` (the viewer wires it to the
motion hold); loads run in `_render()` between the in-memory restore and the
scheduled render, and are admitted through `PdfPageRasterCachePolicy` (an
oversize hit still paints the page, it just isn't retained). Unbound for
editing sessions, exactly like previews and the text cache. Counters live on
`PdfRasterCacheStats` + `PdfDiskCache.debugStats`; codec trade-offs in
`test/benchmark_full_raster_disk_test.dart` and
doc/dev-log/2026-07-29-persistent-full-raster-disk-tier.md.
Exact page rasters live in `PdfPagePreviewCache`'s second LRU, keyed by
`(page, PdfPageRasterSignature)` - index + physical size + paper colour +
annotation visibility + rotation, with the revision checked by `PdfPage`
identity - and bounded by `PdfPageRasterCachePolicy` (max two geometries per
page). `PdfPageRasterWarmPolicy` (`raster_warm.dart`, **disabled by default**)
lets the viewer fill that cache in genuine idle time via
`PdfPagePreviewCache.warmFullRaster` + the viewer's `_warmFullRasters` loop,
gated on `_rasterWarmIdle` (no scroll/zoom/edit/armed tool/deep zoom/queued
render). Warm and on-screen render must price a page identically, so the
ratio/dimension math lives once in `PdfPageRasterGeometry` (renderer.dart) -
never re-derive it. Diagnostics: `PdfViewerController.pageRasterWarmStats`,
`test/benchmark_raster_warm_test.dart`, and the web harness's `warm` scenarios
(`warm-plan-off`/`warm-plan-document`, run as a pair). The app's Auto memory
mode reserves a floor for the page cache **only while a warm policy is active**
(`pdfWarmPageRasterFloorBytes` / `pdfWarmPageRasterEntryFloorBytes` in
app/lib/adaptive_memory.dart, carved from the live-raster budget down to 16 MB,
yielding to 0 when the envelope has genuinely collapsed) - without it the live
floor takes the whole envelope on web and warming is inert. The entry limit is
the real gate there, not the total: `pageBytes ~/ 8` admits nothing over 8 MB
under a 64 MB budget, and a letter page at DPR 2 is ~10 MB. See
doc/dev-log/2026-07-29-idle-full-raster-warm-614.md and
doc/dev-log/2026-07-31-warm-auto-memory-floor-614.md.
Ordinary pages render **through** a scroll rather than waiting it out. Two
halves: a page on screen with nothing of its own to paint asks for its render
on every rebuild (guarded by `PdfPageRenderScheduler.isQueued`) - nothing in
the render intent changes as a page scrolls in, so before this only the
end-of-scroll settle bump queued it, which was the whole "scroll two pages,
wait half a second"; and a request may declare itself `motionSafe` to
`PdfPageRenderScheduler` and re-declare it at `paceUiWork` once the record's
size is known
(`PdfPageView.motionSafeRenders`/`motionSafeMaxCommands`/
`motionSafeMaxImagePixels`; the verdict is a live worker + page-level
XObjects declaring <=1 MP up front, then <=4000 commands and <=1 MP of
actual image draws when the buffer lands, revoked the moment a pass falls
through to a local walk). Ask an image how big it is (/Width x /Height,
`PdfPageRenderer.imageDrawPixels`) rather than treating "has an image" as
"expensive": the first cut of this gate refused any page with an /XObject
and so switched itself off across every ordinary report with a letterhead
mark (`test_corpora/dartpdf/letterhead-report-40p.pdf`, scenario
`wheel-letterhead`, is that class). A cached retained scene is likewise
adopted when it is sharp at the *current* zoom, not only when it carries the
2x `focusedImageDecodeHeadroom` a fresh render aims for - the headroom
arrives as a soft-to-sharp refinement behind the painted page.
While a scroll is in flight grants stay near the destination (`motionSafeHoldRadius`) so a fling does not record every page
it passes. Retention pairs with it: the retained-scene LRU is governed by an
honest byte price (`PdfPagePreviewCache.priceRetainedScene` floors an entry
at the raster it stands in for - the engine's picture estimate under-reports
a text page ~18x) against `pdfDefaultRetainedSceneBytes`. Measure this area with the web
harness's `wheel` scenarios (`tool/perf.sh web wheel-text`) - a continuous
scroll sampled every frame, which is the journey a reader actually makes -
and the `read` ones (`read-text`) for page-to-page navigation. The two are
gated by different things; `read` alone hid the scrolling problem entirely.
See doc/dev-log/2026-08-19-motion-safe-renders.md and
doc/dev-log/2026-08-19-motion-lane-image-budget.md.
Crash recovery for unsaved edits is in (app): while a document is dirty its
bytes are mirrored outside the process, so a crash/OOM kill/closed browser
tab loses nothing. `AutosaveController` (`app/lib/autosave.dart`) tracks a
tab from its first edit until it is saved, closed, or undone back to the
baseline, debouncing writes; `UnsavedChangesStore`
(`unsaved_changes.dart`, backends picked by conditional export in
`unsaved_changes_store.dart` - private files on native, IndexedDB chunks on
web via the shared `idb_web.dart`, nothing in the stub). Because revisions
are byte prefixes of one buffer, a mirror pass **appends only the tail**;
bytes are written first and the `UnsavedRecord` (carrying the committed
`length`) second, so a crash mid-append recovers the previous whole
revision. `EditorScreen._recoverUnsavedChanges` runs before session restore
and reopens each record as a still-dirty tab pointed at its original save
destination (the undo stack does not survive). See
doc/dev-log/2026-07-26-unsaved-changes-crash-recovery.md.
The editing UI is in (dart_pdf_editor `src/editing/`): `PdfEditingController`
owns the edit session - every edit is an incremental save, so revisions
are byte prefixes of one buffer and undo/redo is a stack of lengths;
`PdfViewer(editing:)` injects per-page tool overlays (markup/ink/shapes/
free text/note/stamp; select + move + resize via
`PdfEditor.resizeAnnotation`, which rewrites /Rect and scales the point
arrays - appearances regenerate for shapes/free text, stretch per
§12.5.5 otherwise; see the batch-3 session-1 block), binds undo/redo/delete/escape
shortcuts, and preserves the viewport across same-geometry document
swaps. `PdfEditingToolbar` is the stock chrome. `PdfViewer(editing:)`
(and `formController:`) reads the current revision from the controller
and subscribes to it itself, so the host neither passes `document` nor
rebuilds the viewer as revisions land - `document` is only the
no-controller reader path (`_revisionController`/`_document`/
`_onRevisionControllerChanged` in pdf_viewer.dart). The example app
shows the wiring.
On top of that: style controls (controller carries strokeWidth/opacity/
fontSize; the toolbar's tune button opens a slider popup), an
annotation sidebar (`PdfAnnotationSidebar` - lists by page, tap selects
via `selectAnnotation(page, slot)`, trailing delete), and a content
tool (`PdfEditTool.content`: taps hit-test `PdfPageElements` - cached
per revision in the controller - orange selection chrome; delete via
`deleteElements`, in-line text rewrite via `replaceText`
(`replaceSelectedElementText`), and paragraph reflow via `reflowText`
(`reflowSelectedElementText`) - the element strip's "Reflow paragraph"
action (`pdf-reflow-element-text`) re-wraps the selected line's whole
paragraph, toasting a fallback hint when the shape isn't reflowable;
element ids die with every revision, so any edit clears the element
selection). Page content also **moves**: a drag on the selected element (or
on any element, grabbing it in the same gesture) repositions it via
`moveSelectedElement`, and the arrow keys nudge it - `nudgeSelected` falls
through to the element when no annotation is selected. The drag floats the
artwork as **two** page pictures, not one clipped picture (a bounding box is
not the drawing - clipping one carries whatever overlaps it):
`PdfPageElements.operationsRetaining(keep)` filters the one parse two ways -
the page *without* the element (`_ensureElementLift`'s clean, fills the hole
it leaves) and the element *alone* on transparent paper
(`PdfPageRenderPlan(paper: false)` + `renderPictureWithPlan(operations:)`),
which is what travels. Dropping a text run replaces it with the advance it
owed, so nothing after it in the text object slides. The same pair is held
past the commit (`_holdElementAfterimage`) and painted **unclipped** over the
whole page until the new raster lands - a content edit *drops* the page's
cached raster (`_previews.rebind(changed:)` + `_rasteredPages.removeAll`),
unlike an annotation edit, so without it the page blanks while it re-renders;
`elementLiftSettled` is which of the two modes the painter is in. A
move is the one element edit that keeps its selection, because `moveElements`
preserves element ids. See
doc/dev-log/2026-08-27-reposition-page-content.md and
doc/dev-log/2026-08-27-content-drag-preview-fidelity.md.
UI control seams (non-breaking, ahead of the 7.0 material_ui switch): tokens
(`PdfEditorThemeData`, `PdfViewerThemeData`), surfaces (`headerBuilder` +
`PdfHeaderParts`, menu entry builders), `PdfEditorPresenter` (via
`PdfEditorScope`), `PdfEditorCommands`, and `PdfMaterialHost` so the editor
runs under `CupertinoApp`/`WidgetsApp`; new widgets-only code goes in
`lib/src/design/`, and `tool/check_design_imports.dart` ratchets Material use
down. See doc/dev-log/2026-10-02-editor-ui-control-seams.md.
Toolbar layout: docked by default - solid bands along the window edges
that take layout space (`PdfEditingToolbar(body:)`, wired through
`PdfShellPanelLayout.toolbarFrame`, whose content carries a GlobalKey so the
viewer keeps its state as the frame comes and goes), Bluebeam-style: no group
switcher - the main toolbar (undo/redo, Hand/Select; top by default, or a side
rail) and every group's own toolbar wrap into rows per edge
(`_toolbarArea`), each draggable to any edge (`toolStripDocks`), plus an
always-present fixed-height properties bar (the selection's or armed tool's
options + style). `prefs.toolbarFloating` (View options, app Settings, or the
toolbar layout dialog) brings back the floating cards with the group switcher
(`overlay:`). Each mode remembers its own main edge, tool strips and style
bar. The floating edge uses the original `toolbarDock` key (bottom by
default), the fixed edge `fixedToolbarDock` (top). The floating main bar
keeps its leading drag grip. Customization shows the other grips. Bars are built
inside `_onEdge`, so read `_stripAxis` eagerly, never inside a
`LayoutBuilder`/`Builder` callback. See
doc/dev-log/2026-10-02-dockable-tool-bars-style-bar.md.

Foldables (iPhone Duo, Android): `design/fold.dart`'s `pdfSeparatingFoldOf`
reads a half-open fold/hinge from `MediaQuery.displayFeatures`;
`PdfShellPanelLayout` keeps the viewer in one pane via `PdfFoldAvoid` (an
always-present `Padding`, so posture changes never remount it) and toasts stay
on the trailing pane. Flutter does not yet report the Duo's fold on iOS.
`screenshots.sh duo` captures the two Duo App Store slots. See
doc/dev-log/2026-10-16-iphone-duo-and-foldables.md.
The app's browser-style tabs (strip, overview grid, `DocumentTabs` model,
`MiddleEllipsisText`) live in `packages/dart_pdf_tabs` so other hosts
can reuse them; the app keeps only its extras (cross-window drag, hover
previews, menus) and wires them through `DocumentTabStrip.tabBuilder` - see
doc/dev-log/2026-11-26-dart-pdf-tabs-package.md.
The **Reduce file size** dialog likewise lives in `packages/dart_pdf_optimizer`
(`showPdfOptimizerDialog`, own `DartPdfOptimizerLocalizations`, host save
callback returning `PdfOptimizerSaveOutcome`); the engine stays
`PdfCompressor` in pdf_document and the worker stays in dart_pdf_editor
(`compression_worker.dart`, protocol version bumped with every new option).
Its opt-in `convertScannedLineArt` pass (`compressor_line_art.dart`) rebuilds
scan-vectorizer output - one hairline `m l S` per pixel run - as 1-bit
`/ImageMask`s, splicing the stream via `ContentOperationCursor.offset`; see
doc/dev-log/2026-12-04-scanned-line-art-optimizer-package.md. A drawing too
big for one image is written as abutting tiles (`pdfLineArtMaxTilePixels`).
The pass never holds a whole-drawing bitmap: detection works on merged pixel
runs (`_Runs`), and only inked tiles are rasterized, one at a time under
`maxRasterBytes` (measured: `PdfLineArtStats.peakRasterBytes`, 0 for a
survey). There is no area cap; `maxInkPixels` bounds work and is reported in
`PdfLineArtStats.skipped`. Pixels must be square, and coarse six-digit print
rounding (to 0.75 px) is undone only band by band against the finely printed
grid - see doc/dev-log/2026-12-18-line-art-bounded-tiles-1435.md.
The app suggests the pass unprompted: `EditorScreen._maybeSuggestLineArt`
surveys each newly shown tab on the worker (`PdfLineArtSurveyTask`,
`PdfCompressor.countScannedLineArtStrokes`) and toasts above 50k strokes;
converting at render time was measured and rejected (the scan costs 3-4x a
vector render) - see doc/dev-log/2026-12-06-line-art-suggestion.md. Unconverted,
such pages render through `PdfInterpreter.coalesceHairlineStrokes`: consecutive
opaque same-paint `0 w` strokes reach the device as one path (≤4096 verbs,
pixel-identical because hairline subpaths rasterize independently); a run is
flushed by any operator that could reach the device and by every content loop's
exit, and stays open across resumable-walk chunks so chunked and one-shot walks
record the same commands. Fixture: `buildSyntheticLineArtScan` /
`test_corpora/dartpdf/line-art-scan-1p.pdf`; see
doc/dev-log/2026-12-04-hairline-stroke-runs.md.
Page management UI: `PdfThumbnailSidebar` (editing_thumbnails.dart) -
display-list thumbnails (`renderPicture` replayed scaled, no
rasterization), tap to jump, long-press drag to reorder
(ReorderableListView `onReorderItem` - already index-adjusted), footer
delete; `controller.movePage`/`removePage` clear the slot-based
annotation selection first because page indices shift under it, and
`removePage` is a no-op on the last page. Reorder drag: immediate for
mouse pointers, long-press for touch (custom listener picking the
recognizer per pointer kind). The strip shows a viewport indicator fed
by `PdfViewerController.visiblePageRegion(page)` (fractions 0–1) and
repainted via `viewportChanges` (a separate Listenable so scrolling
doesn't spam controller listeners). `PdfViewer.initialFit` defaults to
`PdfViewerFit.page` (whole first page visible, Chrome-style) - widget
tests that do view-coordinate math pin `initialFit: PdfViewerFit.width`.
`PdfThumbnailView` (same file, exported) is the full-area sibling: a
reflowing `Wrap` grid with the strip's whole control set plus a header
size slider (`thumbnailViewTileWidth` pref), custom drag reorder
(`DragTarget`+`Draggable`/`LongPressDraggable`, mouse-immediate via a
`MouseRegion` hover flag), and a "page picker" tap (`_PageTile.
onActivatePage`). `PdfEditorView` overlays it over the live viewer as a
view mode (`showThumbnailView`, toggled from View options alongside
reflow; `altView` = reflow-or-grid suppresses the panels/toolbar).
Both panels take an external PDF **dropped between two tiles**:
`PdfThumbnailDropController` (editing_thumbnail_drop.dart) is the seam -
panels register a global-position→slot resolver and paint the insertion
marker, the host (which owns the platform drag stream) drives
`dragOver`/`indexAt`/`endDrag` and inserts at the returned index.
`PdfEditorView(thumbnailDropController:)` forwards it; the app wires it
to its `desktop_drop` `DropTarget`, so a positioned drop skips the
open-or-insert dialog. See
doc/dev-log/2026-08-06-thumbnail-file-drop-position.md. The same controller
carries strip tiles dragged *out* of a window (`onPageDragOutside`/
`onPageDropOutside`); the app's `PageDragCoordinator` (page_drag.dart) moves
them into the window under the cursor - see
doc/dev-log/2026-09-23-thumbnail-drag-between-windows.md.

Drawing compare (`src/comparison/`) lines two revisions up, then lists changes
as places on the sheet; keep anything shown while it works still, not animated -
see doc/dev-log/2026-12-23-drawing-compare.md.

## Development session log

Detailed per-session notes (gotchas, file pointers, design rationale)
live in [doc/dev-log/](doc/dev-log/) - **one file per session**, named
`YYYY-MM-DD-slug.md`. Consult them (or git history) when you need the
background on a specific subsystem. Record new session notes by **adding
a new file** there (never append to a shared file - that conflicts on
every concurrent PR); see [doc/dev-log/README.md](doc/dev-log/README.md).
Notes written before 2026-06-22 are in the frozen
[doc/dev-log.md](doc/dev-log.md) archive.
