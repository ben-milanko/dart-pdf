import 'dart:typed_data';

import 'byte_source.dart';
import 'crypto/standard_security_handler.dart';
import 'exceptions.dart';
import 'filters/filters.dart';
import 'lexer.dart';
import 'objects.dart';
import 'parser.dart';
import 'perf/perf.dart';
import 'xref.dart';

/// Populated-range maps for sparse buffers, keyed by the buffer itself.
///
/// A progressive open hands its buffer onward as plain bytes - a host paints
/// the preview through `PdfReader(bytes:)`, which opens its own session over
/// the same buffer - and a `Uint8List` cannot carry "these are the parts of me
/// that hold real bytes" in its type. Recording it here means every later
/// [CosDocument.open] of that exact buffer inherits the map instead of
/// treating the zeros as file content; unreferenced buffers drop out with the
/// expando. Sparseness is a property of the buffer, so this is where it
/// belongs, not in the signature of every widget between the loader and the
/// parser.
final Expando<List<int>> cosSparseBufferRanges =
    Expando<List<int>>('cos populated ranges');

/// A parsed PDF file at the COS level: header, cross-reference machinery, and
/// on-demand object loading. Page-level semantics live in `pdf_document`.
class CosDocument {
  CosDocument._(this.bytes, this._offsetShift, this._xref, this.trailer,
      this.startXref, this._populated);

  /// Half-open `[start, end)` byte ranges of [bytes] that actually hold file
  /// bytes, flattened and sorted, or null when the buffer is the whole file.
  ///
  /// A progressive/ranged open assembles a **sparse** buffer: the header, the
  /// cross-reference chain and the fetched objects are populated, and
  /// everything else - free space, superseded revisions, and (for a
  /// page-scoped first paint) every object outside that page's closure - is
  /// left as zeros. Nothing in the parser can tell those zeros from real
  /// bytes, and 0x00 is PDF whitespace, so a parse that starts in a hole
  /// skips whitespace forward until the next populated byte - hundreds of
  /// megabytes on a large file, per object, on whatever thread asked. That is
  /// exactly what a viewer does the moment it reads an annotation outside the
  /// preview's closure: an 83-page 219 MB pack spent 13.2 s inside one
  /// `page.annotations` call, and answered 0 annotations instead of 65.
  ///
  /// With the ranges known, a hole is a miss instead of a scan: the reference
  /// dangles the same way a not-yet-fetched compressed object already does.
  final List<int>? _populated;

  /// Snapshot of the populated `[start, end)` byte pairs, or null for a
  /// complete buffer. Pass this alongside a copy of [bytes] when reopening
  /// across an isolate boundary: the buffer's identity-keyed map cannot travel
  /// with the copy. Missing objects in a sparse document may be unfetched,
  /// rather than absent from the original file.
  List<int>? get populatedRanges =>
      _populated == null ? null : List<int>.unmodifiable(_populated);

  /// The document image the xref offsets refer to. Grows in place when an
  /// append-only incremental revision is fed through [applyIncrementalUpdate];
  /// the prefix is always byte-identical, so objects cached against the old
  /// buffer stay valid.
  Uint8List bytes;

  /// Offset of the `%PDF-` header. Some files carry junk before the header;
  /// xref offsets are then relative to the header, not the file start.
  final int _offsetShift;

  final Map<int, CosXrefEntry> _xref;
  CosDictionary trailer;

  /// The newest cross-reference section's offset, as declared after the
  /// `startxref` keyword. An incremental update points /Prev here.
  int startXref;

  /// Monotonic generation of this parsed object graph.
  ///
  /// It advances when [applyIncrementalUpdate] folds another append-only
  /// revision into this instance. Higher layers that retain derived state over
  /// the shared COS document can use it to invalidate that state lazily,
  /// without making every incremental revision allocate a brand-new graph.
  int get revision => _revision;
  int _revision = 0;

  // Loaded-object cache keyed by the packed (objectNumber, generation) int
  // (see [_cacheKey]) so [getObject] - the hottest path in the package -
  // resolves a warm object without allocating a CosReference per call (#522).
  final Map<int, CosObject> _cache = {};
  // The refs [_cacheKey] can't pack exactly (see [_packable]): junk
  // generations, and object numbers past 2^32 - which a junk trailer /Size
  // hands [CosIncrementalUpdater]'s allocator. Keyed by the ref itself, so
  // nothing aliases; empty for any sane file.
  final Map<CosReference, CosObject> _unpackedCache = {};
  // Identity-keyed reverse index of [_cache] and [_unpackedCache]: object ->
  // the ref it loaded under. Keeps [referenceTo] O(1) instead of a linear scan
  // of the cache on every call (editing code maps a mutated object back to its
  // number per mutation). Kept in lockstep with both at every insert/remove
  // site.
  final Map<CosObject, CosReference> _reverseCache = Map.identity();
  final Map<int, _ObjectStream> _objectStreams = {};

  // Decoded stream-payload cache (#392). [decodeStreamData] re-runs the whole
  // filter chain (and the cipher, on encrypted files) on every call, and every
  // consumer above pdf_cos decodes the same streams repeatedly - a page's
  // /Contents for render + text-extract + element-enumeration + colour
  // processing, form XObjects and appearances per use, fonts, cmaps, functions.
  //
  // Correct without invalidation: a [CosStream]'s rawBytes and dictionary are
  // immutable for its lifetime, so its decoded bytes are stable, and an edit
  // that changes content builds a *new* stream object (new identity, cache
  // miss). Entries for streams a revision redefined simply become unreachable
  // and age out under the budget. The returned bytes are treated as read-only
  // by every caller (the same contract [decodeStream] already relies on when it
  // returns [CosStream.rawBytes] verbatim for an unfiltered stream) - audited,
  // no consumer writes into a decode result.
  //
  // Insertion-ordered (a plain Map is a LinkedHashMap): a hit reinserts to the
  // MRU end, eviction drops from the LRU front. Bounded two ways so it never
  // competes with the decoded-image budget (#405): a result larger than
  // [_decodedItemCap] is never cached (large image/soft-mask planes are decoded
  // a bounded number of times and cached as pixels elsewhere), and the total is
  // capped at [_decodedCacheBudget].
  final Map<CosStream, Uint8List> _decodedFullCache = Map.identity();
  final Map<_DecodedKey, Uint8List> _decodedFilteredCache = {};
  int _decodedCacheBytes = 0;

  /// Largest decoded result the cache will hold, in bytes. Bigger results
  /// (multi-megapixel image / soft-mask planes) are never cached - they are
  /// decoded a bounded number of times and their pixels live in the
  /// decoded-image cache, so caching their raw planes here would just crowd out
  /// the small, hot streams. Tunable by memory-constrained hosts (and tests).
  static int decodedStreamCacheItemCapBytes = 1 << 20; // 1 MB

  /// Total bytes the decoded-stream cache retains before evicting
  /// least-recently-used entries. Tunable by memory-constrained hosts.
  static int decodedStreamCacheBudgetBytes = 16 << 20; // 16 MB

  /// Bytes currently held in the decoded-stream cache - test/diagnostic hook.
  int get debugDecodedCacheBytes => _decodedCacheBytes;

  /// Drops every cached decoded stream payload and returns the bytes that
  /// released. For hosts relieving memory pressure (a render worker told to
  /// trim): nothing else changes, and the next read of each stream decodes it
  /// again, to the same bytes.
  int trimDecodedStreamCache() {
    final freed = _decodedCacheBytes;
    _decodedFullCache.clear();
    _decodedFilteredCache.clear();
    _decodedCacheBytes = 0;
    return freed;
  }

  StandardSecurityHandler? _encryption;
  int? _encryptObjectNumber;

  /// The /Encrypt dictionary [_encryption] was derived from, indirect
  /// entries inlined ([_inlineEncrypt]): what [openAppended] compares a
  /// revision's /Encrypt with before donating the handler. Kept apart from
  /// the live object because [applyIncrementalUpdate] keeps the handler while
  /// a folded revision may redefine that object. Null when unencrypted, or
  /// when the dictionary nests deeper than [_sameCos] follows (no donation).
  CosObject? _authenticatedEncrypt;

  /// Object numbers currently mid-parse, guarding against definitions
  /// that reference their own object (fuzzed and corrupt files).
  final Set<int> _loadingObjects = {};

  /// `N G obj` headers found by scanning the file, built only when an
  /// xref offset turns out to point at the wrong object.
  Map<int, CosXrefEntry>? _scannedHeaders;

  /// The active security handler, or null for unencrypted documents.
  StandardSecurityHandler? get encryption => _encryption;

  bool get isEncrypted => _encryption != null;

  /// Object number of the /Encrypt dictionary, whose strings stay raw.
  int? get encryptObjectNumber => _encryptObjectNumber;

  /// Opens a document. For encrypted files [password] is tried first as
  /// the user and then as the owner password; the default empty password
  /// is what most "owner-locked" business documents expect. Throws
  /// [CosPasswordException] when it opens neither.
  ///
  /// When the cross-reference machinery is broken (missing `startxref`,
  /// corrupt offsets, truncated tables), falls back to rebuilding the xref
  /// by scanning the file for object headers - see [_recover].
  /// [populatedRanges] declares which parts of [bytes] were actually read,
  /// for the sparse buffer a ranged/progressive open assembles (see
  /// [_populated]). Flattened, sorted, non-overlapping `[start, end)` pairs in
  /// buffer coordinates. Null - the default, and every whole-file open - means
  /// the buffer is complete.
  static CosDocument open(Uint8List bytes,
          {String password = '', List<int>? populatedRanges}) =>
      _open(bytes, password, populatedRanges, null);

  /// Opens [bytes] - another revision of this document: its own bytes with
  /// incremental updates appended, such as an editor's save over it, or the
  /// shorter prefix an earlier revision ended at (an editor's undo) - reusing
  /// this document's already-authenticated security handler, so a revision
  /// this process just wrote to an encrypted file reopens without the
  /// password being threaded through again, and without re-running the
  /// password check (for AES-256, Algorithm 2.B: ~10 ms native, ~75 ms on
  /// the web). The handler is donated only while the revision points at the
  /// same /Encrypt object with the same entries (key material, permissions
  /// and crypt filters); otherwise (and for an unencrypted document) this is
  /// an ordinary [open] with [password].
  CosDocument openAppended(Uint8List bytes, {String password = ''}) =>
      _open(bytes, password, null, this);

  static CosDocument _open(Uint8List bytes, String password,
      List<int>? populatedRanges, CosDocument? keysFrom) {
    final t0 = PdfPerf.begin();
    // Owned and growable: [applyIncrementalUpdate] extends it in place, and a
    // caller's literal may be neither.
    final declared = populatedRanges ?? cosSparseBufferRanges[bytes];
    final populated = declared == null ? null : List<int>.of(declared);
    if (populated != null) {
      cosSparseBufferRanges[bytes] = List<int>.unmodifiable(populated);
    }
    if (PdfPerf.enabled) {
      PdfPerf.sink?.call('cos open bytes=${bytes.length} '
          '${populated == null ? 'whole-file' : 'sparse spans=${populated.length >> 1}'}');
    }
    try {
      final shift = _findHeader(bytes);
      try {
        final document = _openFromXref(bytes, shift, populated);
        document._initEncryption(password, keysFrom);
        final root = document.resolve(document.trailer['Root']);
        if (root is! CosDictionary) {
          throw CosParseException('trailer /Root does not resolve');
        }
        return document;
      } on CosPasswordException {
        rethrow;
      } on UnsupportedEncryptionException {
        rethrow;
      } on Exception {
        // broken xref chain or trailer - fall through to recovery
      } on RangeError {
        // ditto: an xref offset pointing outside the file
      }
      return _recover(bytes, shift, password, populated, keysFrom);
    } finally {
      PdfPerf.end(PdfPerfPhase.docOpen, t0);
    }
  }

  /// Feeds an append-only incremental revision into this already-parsed
  /// document in place, so a caller holding an open document (a render worker)
  /// need not re-open and re-parse the whole xref chain to see one page's edit.
  ///
  /// [newBytes] must begin with this document's current [bytes] (a strict
  /// prefix) and carry one or more appended incremental-update sections. Only
  /// the cross-reference sections newer than the current [startXref] are
  /// parsed; their entries replace the matching ones (newest wins), the trailer
  /// is refreshed (keeping keys the newest section omits, like /Root), and the
  /// cached state of every object the update redefined is evicted so the next
  /// resolve re-reads it from the appended bytes. Returns the set of redefined
  /// object numbers.
  ///
  /// A document opened through xref recovery ([startXref] 0) takes updates
  /// too: [CosIncrementalUpdater] chains its section to it with `/Prev 0`,
  /// which is exactly where this walk stops, and the appended entries override
  /// the recovered ones - the same "last definition wins" a recovery of the
  /// new bytes applies. Its first update gives it a real [startXref], so later
  /// ones chain normally. Only a chain confined to the appended bytes is taken
  /// that way: the recovered entries replace whatever the old bytes' broken
  /// sections say, so a section reached below them is refused.
  ///
  /// Throws when the update cannot be applied incrementally ([newBytes] is not
  /// an append, the appended xref chain is malformed, or - on a recovered
  /// document - it adds no section or reaches into the old bytes); the caller
  /// should re-open from scratch instead.
  ///
  /// Each applied update is journaled, so [rollbackTo] can take the document
  /// back to where it was before.
  Set<int> applyIncrementalUpdate(Uint8List newBytes) {
    if (newBytes.length <= bytes.length) {
      throw CosParseException('incremental update is not an append');
    }
    // Walk only the sections appended past the previous newest one; the
    // reader stops descending at the old startxref (everything below it is
    // already loaded). First occurrence among the appended sections wins and
    // overrides whatever the old chain held for that object.
    final recovered = startXref <= 0;
    final reader = CosXrefReader(newBytes, shift: _offsetShift);
    final newStartXref = reader.findStartXref();
    final appended = reader.walkFrom(newStartXref,
        stopAt: startXref,
        floor: recovered ? bytes.length - _offsetShift : null);
    if (recovered && !appended.parsedSection) {
      // Nothing to fold: a re-open would rescan the appended bytes instead.
      throw CosParseException('update to a recovered document adds no section');
    }
    final changed = appended.entries.keys.toSet();
    final populated = _populated;
    _journal.add(_AppliedUpdate(
      length: bytes.length,
      startXref: startXref,
      // Not copied: a folded section's trailer is merged into a new dictionary
      // below, so this one stays the previous revision's.
      trailer: trailer,
      previous: {for (final number in changed) number: _xref[number]},
      populatedLength: populated?.length ?? 0,
      populatedEnd: populated == null || populated.isEmpty ? 0 : populated.last,
    ));
    if (_journal.length > _maxJournaledUpdates) _journal.removeAt(0);
    appended.entries.forEach((number, entry) => _xref[number] = entry);

    // An appended revision is real bytes end to end, so a sparse buffer's hole
    // map has to grow with it - otherwise every object the update defines
    // would read as an unfetched hole and the revision would apply invisibly.
    if (populated != null) {
      if (populated.isNotEmpty && populated.last == bytes.length) {
        populated[populated.length - 1] = newBytes.length;
      } else {
        populated.addAll([bytes.length, newBytes.length]);
      }
      cosSparseBufferRanges[newBytes] = List<int>.unmodifiable(populated);
    }
    bytes = newBytes;
    startXref = newStartXref;
    // Only a section the walk actually parsed carries a trailer to refresh the
    // doc-level one with (a fully pruned walk leaves the base trailer intact).
    if (appended.parsedSection) {
      // The newest trailer wins, but an incremental trailer may omit doc-level
      // keys (/Root, /Encrypt, /ID) that still carry over from the base.
      final merged = CosDictionary();
      trailer.entries.forEach((key, value) => merged.entries[key] = value);
      appended.trailer.entries
          .forEach((key, value) => merged.entries[key] = value);
      trailer = merged;
    }

    // Drop cached state for every redefined object so the next resolve re-reads
    // it from the appended bytes; untouched objects keep their warm cache.
    _evictRedefined(changed);
    return changed;
  }

  /// Takes this document back to an earlier revision that
  /// [applyIncrementalUpdate] advanced it past: the undo counterpart of that
  /// method, for a holder whose buffer shrinks back to a prefix (a render
  /// worker following an editor's undo). [length] is that revision's byte
  /// length, and [bytes] must still hold it as their prefix.
  ///
  /// Restores the xref entries, trailer, [startXref] and populated ranges the
  /// undone revisions replaced, views [bytes] down to [length], and evicts only
  /// the objects those revisions redefined - every untouched object, and
  /// anything keyed on its identity (decoded-image caches), stays warm - then
  /// advances [revision]. Returns the evicted object numbers and how many
  /// revisions were undone: `steps` 0 (nothing evicted) when [length] is the
  /// current one.
  ///
  /// Returns null, changing nothing, when [length] is not a revision this
  /// document can return to: never journaled (it was opened there, or it lies
  /// further back than the 256 most recent updates), or the prefix no
  /// longer ends with the `startxref` that revision had - the caller re-opens
  /// the prefix instead. A document opened through recovery fails that check
  /// at the revision it was opened at unless the broken file happened to
  /// declare `startxref 0`, and then restoring is exact anyway.
  ({Set<int> changed, int steps})? rollbackTo(int length) {
    if (length == bytes.length) return (changed: <int>{}, steps: 0);
    var index = _journal.length - 1;
    while (index >= 0 && _journal[index].length > length) {
      index--;
    }
    if (index < 0 || _journal[index].length != length) return null;
    final target = _journal[index];
    final prefix = Uint8List.sublistView(bytes, 0, length);
    try {
      final declared =
          CosXrefReader(prefix, shift: _offsetShift).findStartXref();
      if (declared != target.startXref) return null;
    } on Exception {
      return null;
    } on RangeError {
      return null;
    }

    // Newest first, so a number several undone revisions redefined ends at
    // the value it had before the oldest of them.
    final changed = <int>{};
    for (var i = _journal.length - 1; i >= index; i--) {
      _journal[i].previous.forEach((number, entry) {
        changed.add(number);
        if (entry == null) {
          _xref.remove(number);
        } else {
          _xref[number] = entry;
        }
      });
    }
    final steps = _journal.length - index;
    _journal.length = index;

    // [applyIncrementalUpdate] only ever extends the last range or appends
    // ranges, so cutting back to the old count and end restores the snapshot.
    final populated = _populated;
    if (populated != null) {
      populated.length = target.populatedLength;
      if (populated.isNotEmpty) populated.last = target.populatedEnd;
      cosSparseBufferRanges[prefix] = List<int>.unmodifiable(populated);
    }
    bytes = prefix;
    startXref = target.startXref;
    trailer = target.trailer;
    _evictRedefined(changed);
    return (changed: changed, steps: steps);
  }

  /// Revisions [rollbackTo] can undo, oldest first: one entry per
  /// [applyIncrementalUpdate], capped at [_maxJournaledUpdates].
  final List<_AppliedUpdate> _journal = [];

  /// How many updates back [rollbackTo] reaches. Each entry is a few dozen
  /// bytes plus the xref entries its revision replaced.
  static const int _maxJournaledUpdates = 256;

  bool _hasNonZeroGenCached = false;
  int? _maxObjectNumberCache;

  /// Cached highest object number across the xref, avoiding O(N) scans in
  /// [CosIncrementalUpdater] on every interactive edit.
  int get maxObjectNumber {
    final cached = _maxObjectNumberCache;
    if (cached != null) return cached;
    var maxNum = 0;
    for (final n in _xref.keys) {
      if (n > maxNum) maxNum = n;
    }
    return _maxObjectNumberCache = maxNum;
  }

  /// Drops the cached state of every object in [redefined] - loaded objects
  /// (both caches and the reverse index) and parsed object streams - with the
  /// lazily built header scan, and advances [revision]: what a revision that
  /// redefines those objects, forward ([applyIncrementalUpdate]) or back
  /// ([rollbackTo]), leaves stale. Untouched objects keep their warm cache.
  void _evictRedefined(Set<int> redefined) {
    _maxObjectNumberCache = null;
    if (!_hasNonZeroGenCached) {
      for (final number in redefined) {
        if (number >= 0 && number < _objectNumberLimit) {
          final obj = _cache.remove(number);
          if (obj != null) {
            final reverse = _reverseCache[obj];
            if (reverse != null &&
                reverse.objectNumber == number &&
                reverse.generation == 0) {
              _reverseCache.remove(obj);
            }
          }
        }
        _objectStreams.remove(number);
      }
    } else {
      _cache.removeWhere((key, obj) {
        if (!redefined.contains(_objectNumberOf(key))) return false;
        final reverse = _reverseCache[obj];
        if (reverse != null &&
            _packable(reverse.objectNumber, reverse.generation) &&
            _cacheKey(reverse.objectNumber, reverse.generation) == key) {
          _reverseCache.remove(obj);
        }
        return true;
      });
      _objectStreams.removeWhere((number, _) => redefined.contains(number));
    }
    if (_unpackedCache.isNotEmpty) {
      _unpackedCache.removeWhere((ref, obj) {
        if (!redefined.contains(ref.objectNumber)) return false;
        if (_reverseCache[obj] == ref) _reverseCache.remove(obj);
        return true;
      });
    }
    _scannedHeaders = null;
    _revision++;
  }

  /// Opens a document from an asynchronous, random-access [source], fetching
  /// only the byte ranges it needs (header, cross-reference chain, and the
  /// live objects) instead of requiring the whole file up front. Falls back
  /// to a full sequential download when the source cannot serve useful
  /// ranges or the cross-reference machinery is broken. See [PdfByteSource]
  /// and [openCosDocumentFromSource].
  static Future<CosDocument> openSource(
    PdfByteSource source, {
    String password = '',
    PdfSourceLoadOptions options = const PdfSourceLoadOptions(),
  }) =>
      openCosDocumentFromSource(source, password: password, options: options);

  static CosDocument _openFromXref(
      Uint8List bytes, int shift, List<int>? populated) {
    final t0 = PdfPerf.begin();
    try {
      final xref = CosXrefReader(bytes, shift: shift).read();
      return CosDocument._(
          bytes, shift, xref.entries, xref.trailer, xref.startXref, populated);
    } finally {
      PdfPerf.end(PdfPerfPhase.xrefParse, t0);
    }
  }

  /// Last-resort open for files whose cross-reference machinery is broken:
  /// rebuilds the xref by scanning the whole file for `N G obj` headers
  /// (the last definition of each object number wins, matching
  /// incremental-update semantics), recovers the trailer from `trailer`
  /// dictionaries and cross-reference stream dictionaries, indexes any
  /// object streams so compressed objects stay reachable, and - failing a
  /// recovered /Root - locates the catalog by its /Type.
  static CosDocument _recover(Uint8List bytes, int shift, String password,
      List<int>? populated, CosDocument? keysFrom) {
    final t0 = PdfPerf.begin();
    PdfPerf.add(PdfPerfCount.xrefRecovered);
    PdfPerf.event(PdfPerfEvent.xrefRecoveryTriggered, 'bytes=${bytes.length}');
    try {
      return _recoverTimed(bytes, shift, password, populated, keysFrom);
    } finally {
      PdfPerf.end(PdfPerfPhase.xrefRecovery, t0);
    }
  }

  static CosDocument _recoverTimed(Uint8List bytes, int shift, String password,
      List<int>? populated, CosDocument? keysFrom) {
    final trailerKeywords = <int>[];
    final entries =
        _scanObjectHeaders(bytes, shift, populated, trailers: trailerKeywords);
    if (entries.isEmpty) {
      throw CosParseException(
          'cross-reference recovery found no objects in the file');
    }

    // Recover the trailer: merge every `trailer` dictionary in file order
    // (later revisions win), then doc-level keys from any xref stream
    // dictionaries (files without the trailer keyword).
    final trailer = CosDictionary();
    for (final t in trailerKeywords) {
      try {
        final candidate =
            CosParser(bytes, offset: t + 'trailer'.length).parseObject();
        if (candidate is CosDictionary) {
          candidate.entries.forEach((key, value) {
            trailer.entries[key] = value;
          });
        }
      } on Exception {
        // junk that happens to contain the keyword
      }
    }

    final document =
        CosDocument._(bytes, shift, entries, trailer, 0, populated);

    // Doc-level keys from xref stream dictionaries. This pass runs before
    // encryption is initialized (it has to: it may recover /Encrypt), so
    // every loaded object is dropped from the cache afterwards.
    const docKeys = ['Root', 'Info', 'Encrypt', 'ID'];
    for (final number in List.of(entries.keys)) {
      try {
        final object = document.getObject(number, entries[number]!.generation);
        if (object is! CosStream) continue;
        final type = object.dictionary['Type'];
        if (type is! CosName || type.value != 'XRef') continue;
        for (final key in docKeys) {
          final value = object.dictionary[key];
          if (value != null) trailer.entries[key] = value;
        }
      } on Exception {
        continue;
      }
    }
    document._cache.clear();
    document._unpackedCache.clear();
    document._reverseCache.clear();
    document._objectStreams.clear();

    document._initEncryption(password, keysFrom);

    // Index object streams so compressed objects resolve. Direct
    // definitions found by the scan win over compressed ones. The
    // "/N pairs, /First offset" wire format is parsed by the object-stream
    // decoder itself ([_objectStream]) so a lenience fix there reaches
    // recovery too - recovery only decides which streams to index.
    for (final number in List.of(entries.keys)) {
      final entry = entries[number]!;
      if (entry.type != CosXrefEntryType.inUse) continue;
      try {
        final object = document.getObject(number, entry.generation);
        if (object is! CosStream) continue;
        final type = object.dictionary['Type'];
        if (type is! CosName || type.value != 'ObjStm') continue;
        final stream = document._objectStream(number);
        for (var index = 0; index < stream.index.length; index++) {
          final objectNumber = stream.index[index].$1;
          entries.putIfAbsent(
              objectNumber, () => CosXrefEntry.compressed(number, index));
        }
      } on Exception {
        // a stream that fails to decode loses only its compressed objects
      }
    }

    // No /Root recovered? Find the catalog by type.
    if (document.resolve(trailer['Root']) is! CosDictionary) {
      trailer.entries.remove('Root');
      for (final number in List.of(entries.keys)) {
        try {
          final entry = entries[number]!;
          final object = document.getObject(number, entry.generation);
          if (object is CosDictionary) {
            final type = document.resolve(object['Type']);
            if (type is CosName && type.value == 'Catalog') {
              trailer.entries['Root'] = CosReference(number, entry.generation);
              break;
            }
          }
        } on Exception {
          continue;
        }
      }
    }

    var maxNumber = 0;
    for (final number in entries.keys) {
      if (number > maxNumber) maxNumber = number;
    }
    trailer.entries.putIfAbsent('Size', () => CosInteger(maxNumber + 1));
    return document;
  }

  /// Scans the whole file for `N G obj` headers; the last definition of
  /// each object number wins, matching incremental-update semantics.
  /// [populated] bounds the scan to the byte ranges a sparse buffer actually
  /// holds (see [_populated]); a hole is all zeros, so scanning it can only
  /// cost time.
  ///
  /// [trailers], when given, collects the offset of every `trailer` keyword
  /// in the same pass (in file order, non-overlapping), so recovery reads the
  /// file once instead of once per keyword.
  ///
  /// One Horspool pass over a 3-byte window for both keywords (`obj` and the
  /// `tra` of `trailer`): the window's last byte says how far along the next
  /// possible match can start ([_scanSkip]), so most bytes are never compared.
  /// A byte-at-a-time scan and a separate `trailer` search were each about
  /// half of a recovery open on a large file.
  static Map<int, CosXrefEntry> _scanObjectHeaders(
      Uint8List bytes, int shift, List<int>? populated,
      {List<int>? trailers}) {
    final entries = <int, CosXrefEntry>{};
    final n = bytes.length;
    final skip = _scanSkip;
    var hole = 0; // index of the populated range the cursor is at or before
    var i = shift;
    while (i + 3 <= n) {
      if (populated != null) {
        while (
            hole * 2 + 1 < populated.length && i >= populated[hole * 2 + 1]) {
          hole++;
        }
        if (hole * 2 >= populated.length) break;
        if (i < populated[hole * 2]) {
          i = populated[hole * 2];
          continue;
        }
      }
      final last = bytes[i + 2];
      final step = skip[last];
      if (step != 0) {
        i += step;
        continue;
      }
      if (last == 0x6A /* j */) {
        if (bytes[i] == 0x6F /* o */ &&
            bytes[i + 1] == 0x62 /* b */ &&
            !(i + 3 < n && CosLexer.isRegular(bytes[i + 3]))) {
          final header = _objectHeaderBefore(bytes, i, shift);
          if (header != null) {
            final (start, objectNumber, generation) = header;
            entries[objectNumber] =
                CosXrefEntry.inUse(start - shift, generation);
          }
        }
      } else if (trailers != null &&
          i + 7 <= n &&
          bytes[i] == 0x74 /* t */ &&
          bytes[i + 1] == 0x72 /* r */ &&
          bytes[i + 3] == 0x69 /* i */ &&
          bytes[i + 4] == 0x6C /* l */ &&
          bytes[i + 5] == 0x65 /* e */ &&
          bytes[i + 6] == 0x72 /* r */) {
        // Neither keyword can start inside `trailer`, so skip all of it.
        trailers.add(i);
        i += 7;
        continue;
      }
      i++;
    }
    return entries;
  }

  /// [_scanObjectHeaders]' skip table: for each possible last byte of the
  /// 3-byte window, how far the window can advance before that byte could line
  /// up with `obj` or `tra`. `o`/`t` sit two before the end, `b`/`r` one, and
  /// `j`/`a` end a candidate (0: compare in place). The six letters are
  /// distinct, so each has one shift.
  static final Uint8List _scanSkip = Uint8List(256)
    ..fillRange(0, 256, 3)
    ..[0x6F] = 2 // o
    ..[0x62] = 1 // b
    ..[0x6A] = 0 // j
    ..[0x74] = 2 // t
    ..[0x72] = 1 // r
    ..[0x61] = 0; // a

  /// Walks backwards from an `obj` keyword over `N G `, returning the
  /// offset of the object number and the parsed numbers, or null when the
  /// bytes before the keyword are not an object header.
  static (int, int, int)? _objectHeaderBefore(
      Uint8List bytes, int at, int shift) {
    var p = at - 1;
    var end = p;
    while (p >= shift && CosLexer.isWhitespace(bytes[p])) {
      p--;
    }
    if (p == end) return null;
    final genEnd = p;
    while (p >= shift && bytes[p] >= 0x30 && bytes[p] <= 0x39) {
      p--;
    }
    if (p == genEnd || genEnd - p > 5) return null;
    final genStart = p + 1;
    end = p;
    while (p >= shift && CosLexer.isWhitespace(bytes[p])) {
      p--;
    }
    if (p == end) return null;
    final numEnd = p;
    while (p >= shift && bytes[p] >= 0x30 && bytes[p] <= 0x39) {
      p--;
    }
    if (p == numEnd || numEnd - p > 10) return null;
    final numStart = p + 1;
    if (p >= shift && CosLexer.isRegular(bytes[p])) return null;
    var objectNumber = 0;
    for (var d = numStart; d <= numEnd; d++) {
      objectNumber = objectNumber * 10 + (bytes[d] - 0x30);
    }
    if (objectNumber == 0) return null;
    var generation = 0;
    for (var d = genStart; d <= genEnd; d++) {
      generation = generation * 10 + (bytes[d] - 0x30);
    }
    return (numStart, objectNumber, generation);
  }

  /// Installs the security handler when the trailer carries /Encrypt.
  /// Runs before any other object loads, so only the /Encrypt dictionary
  /// itself (whose strings stay raw by design) is parsed undecrypted.
  /// [keysFrom] ([openAppended]) donates its handler when this revision
  /// still points at the same /Encrypt object, unchanged from the dictionary
  /// that handler was derived from, skipping authentication.
  void _initEncryption(String password, [CosDocument? keysFrom]) {
    final encryptRef = trailer['Encrypt'];
    final encrypt = resolve(encryptRef);
    if (encrypt is! CosDictionary) return;
    if (encryptRef is CosReference) {
      _encryptObjectNumber = encryptRef.objectNumber;
    }
    final donor = keysFrom?._encryption;
    if (donor != null &&
        keysFrom!._encryptObjectNumber == _encryptObjectNumber &&
        _sameEncryptDictionary(encrypt, keysFrom)) {
      _encryption = donor;
      _authenticatedEncrypt = keysFrom._authenticatedEncrypt;
      return;
    }
    Uint8List? firstId;
    final id = resolve(trailer['ID']);
    if (id is CosArray && id.length > 0) {
      final first = resolve(id[0]);
      if (first is CosString) firstId = first.bytes;
    }
    // Snapshot before the handler is installed: once [_encryption] is set,
    // any indirect sub-object of /Encrypt that loads for the first time is
    // decrypted, while a later revision's [_sameEncryptDictionary] resolves
    // (before its own handler) to the raw bytes - and they would never match.
    final snapshot = _inlineEncrypt(encrypt, resolve, 0);
    _encryption = StandardSecurityHandler.fromEncrypt(
        encrypt, firstId, password, resolve);
    _authenticatedEncrypt = snapshot;
  }

  /// Whether [encrypt] is, entry for entry, the /Encrypt dictionary [donor]'s
  /// handler was derived from ([_authenticatedEncrypt]) - not merely the one
  /// [donor]'s trailer points at now. The handler is a function of that
  /// dictionary alone (the password check and key wrapping in /O, /U, /OE,
  /// /UE; the key inputs /P, /Length, /EncryptMetadata; the ciphers in /V,
  /// /CF, /StmF, /StrF) plus /ID[0] - which an editor keeps across revisions
  /// (§14.4) - and the password. The object number alone does not prove it
  /// unchanged: a revision may rewrite that object under the same number (new
  /// key material, or only a different crypt filter), and then must
  /// authenticate afresh.
  bool _sameEncryptDictionary(CosDictionary encrypt, CosDocument donor) {
    final theirs = donor._authenticatedEncrypt;
    return theirs != null && _sameCos(encrypt, resolve, theirs, _direct, 0);
  }

  /// [object] with every reference inside it resolved and inlined, to the
  /// depth [_sameCos] compares; null past that depth.
  static CosObject? _inlineEncrypt(
      CosObject? object, CosObject Function(CosObject?) resolve, int depth) {
    final x = resolve(object);
    if (x is CosDictionary) {
      if (depth > 4) return null;
      final out = <String, CosObject>{};
      for (final MapEntry(:key, :value) in x.entries.entries) {
        final inlined = _inlineEncrypt(value, resolve, depth + 1);
        if (inlined == null) return null;
        out[key] = inlined;
      }
      return CosDictionary(out);
    }
    if (x is CosArray) {
      if (depth > 4) return null;
      final out = <CosObject>[];
      for (final item in x.items) {
        final inlined = _inlineEncrypt(item, resolve, depth + 1);
        if (inlined == null) return null;
        out.add(inlined);
      }
      return CosArray(out);
    }
    return x;
  }

  /// The resolver for an already-inlined tree ([_authenticatedEncrypt]).
  static CosObject _direct(CosObject? object) => object ?? CosNull.instance;

  /// Structural equality of [a] (resolved in [resolveA]) and [b] (in
  /// [resolveB]): strings by bytes, names/numbers/booleans by value,
  /// dictionaries and arrays entry for entry. Anything deeper than an
  /// /Encrypt dictionary's crypt filters answers false, which only costs the
  /// donation.
  static bool _sameCos(CosObject? a, CosObject Function(CosObject?) resolveA,
      CosObject? b, CosObject Function(CosObject?) resolveB, int depth) {
    final x = resolveA(a), y = resolveB(b);
    if (x is CosDictionary) {
      if (y is! CosDictionary ||
          depth > 4 ||
          x.entries.length != y.entries.length) {
        return false;
      }
      for (final MapEntry(:key, :value) in x.entries.entries) {
        if (!y.containsKey(key) ||
            !_sameCos(value, resolveA, y[key], resolveB, depth + 1)) {
          return false;
        }
      }
      return true;
    }
    if (x is CosArray) {
      if (y is! CosArray || depth > 4 || x.length != y.length) return false;
      for (var i = 0; i < x.length; i++) {
        if (!_sameCos(x[i], resolveA, y[i], resolveB, depth + 1)) return false;
      }
      return true;
    }
    return x == y; // CosString compares its bytes
  }

  /// The version from the file header, e.g. `1.7`. The catalog's /Version
  /// entry, when present and newer, overrides this (not yet considered).
  String get version {
    var p = _offsetShift + '%PDF-'.length;
    final sb = StringBuffer();
    while (p < bytes.length && !CosLexer.isWhitespace(bytes[p])) {
      sb.writeCharCode(bytes[p++]);
    }
    return sb.toString();
  }

  CosDictionary get catalog {
    final root = resolve(trailer['Root']);
    if (root is! CosDictionary) {
      throw CosParseException('document has no /Root catalog');
    }
    return root;
  }

  /// Object numbers known to the cross-reference machinery.
  Iterable<int> get objectNumbers => _xref.keys;

  /// Offset of the `%PDF-` header; xref offsets are relative to it.
  int get headerOffset => _offsetShift;

  CosXrefEntry? xrefEntry(int objectNumber) => _xref[objectNumber];

  /// The trailer's declared /Size (one past the highest object number).
  int get declaredSize {
    final size = resolve(trailer['Size']);
    return size is CosInteger ? size.value : 0;
  }

  /// Finds the reference under which [object] was loaded, or null if it is
  /// not an already-loaded indirect object. Identity-based; used by editing
  /// code to map a mutated object back to its number.
  CosReference? referenceTo(CosObject object) => _reverseCache[object];

  /// Registers an in-memory [object] under [ref] as if it had been loaded
  /// from the file, so it resolves (and [referenceTo] finds it) before the
  /// pending update is saved. [CosIncrementalUpdater.addObject] calls this
  /// for every object it allocates.
  void adoptObject(CosReference ref, CosObject object) => _store(ref, object);

  /// Caches [object] under [ref] - packed when [_packable], otherwise in the
  /// side map - and records the reverse mapping.
  void _store(CosReference ref, CosObject object) {
    final objectNumber = ref.objectNumber;
    final generation = ref.generation;
    if (_packable(objectNumber, generation)) {
      if (generation != 0) _hasNonZeroGenCached = true;
      _cache[_cacheKey(objectNumber, generation)] = object;
    } else {
      _unpackedCache[ref] = object;
    }
    _reverseCache[object] = ref;
  }

  /// Packs (objectNumber, generation) into one int cache key, with the object
  /// number in the low 32 bits. The low bits must carry the object number:
  /// the VM/AOT/wasm `int.hashCode` is a multiply that keeps trailing zero
  /// bits, so the old `objectNumber * 65536 + generation` put every key's low
  /// 16 bits at zero and piled a large document's keys into shared
  /// linear-probe chains (~8 us per lookup at 29k cached objects instead of
  /// ~20 ns; full-graph walks like compaction spent most of their time there).
  /// Don't "simplify" it back. Generation-0 keys - nearly every object - are
  /// the object numbers themselves, which also keeps them under 2^30, on
  /// dart2js's fast numeric-key path.
  ///
  /// Only [_packable] refs get a packed key: an object number in 0..2^32-1 and
  /// a generation in 0..65535 (the xref field's range - an object body or a
  /// reference can still carry any integer). Every key is then unique and
  /// below 2^48, exact on dart2js's 53-bit ints too. Anything else lives in
  /// [_unpackedCache], keyed by the [CosReference] itself - including the
  /// object numbers past 2^32 that [CosIncrementalUpdater] allocates from a
  /// junk trailer /Size, which must keep resolving. Multiplication, not
  /// `<< 32`: JS bitwise operators truncate to 32 bits under dart2js.
  static int _cacheKey(int objectNumber, int generation) =>
      generation * _objectNumberLimit + objectNumber;

  /// Whether [_cacheKey] holds (objectNumber, generation) exactly.
  static bool _packable(int objectNumber, int generation) =>
      objectNumber >= 0 &&
      objectNumber < _objectNumberLimit &&
      generation >= 0 &&
      generation <= _maxPackedGeneration;

  /// The object number [_cacheKey] packed into [key]. `%`, not `&`, for the
  /// same dart2js reason.
  static int _objectNumberOf(int key) => key % _objectNumberLimit;

  /// One past the largest object number [_cacheKey] packs.
  static const int _objectNumberLimit = 0x100000000;

  /// The largest generation [_cacheKey] packs: the 5-digit xref field's max.
  static const int _maxPackedGeneration = 0xFFFF;

  /// [_cacheKey], exposed as a test hook. Not part of the stable API.
  static int debugCacheKey(int objectNumber, int generation) =>
      _cacheKey(objectNumber, generation);

  /// Loads an object by number, parsing it on first access.
  CosObject getObject(int objectNumber, int generation) {
    if (!_packable(objectNumber, generation)) {
      return _unpackedCache[CosReference(objectNumber, generation)] ??
          _load(objectNumber, generation);
    }
    final cached = _cache[_cacheKey(objectNumber, generation)];
    if (cached != null) return cached;
    return _load(objectNumber, generation);
  }

  /// [getObject]'s miss path: parses the object and caches it (unless it is
  /// missing or re-entrant, which answer null uncached).
  CosObject _load(int objectNumber, int generation) {
    final entry = _xref[objectNumber];
    if (entry == null) return CosNull.instance;

    // A re-entrant request means the object's own definition references
    // itself (a stream whose /Length is `N 0 R` for object N). Answer
    // null without caching: the parser treats the junk length leniently
    // and scans for "endstream" instead.
    if (!_loadingObjects.add(objectNumber)) return CosNull.instance;
    // Count only - this is the hottest path in the package; no clock reads.
    PdfPerf.add(PdfPerfCount.objectsLoaded);
    final CosObject result;
    try {
      switch (entry.type) {
        case CosXrefEntryType.free:
          result = CosNull.instance;
        case CosXrefEntryType.inUse:
          // A junk target or one holding a different object means the
          // xref offsets are off (shifted, or regenerated wrong) - fall
          // back to a one-time scan for `N G obj` headers, and failing
          // that treat the reference as dangling.
          final indirect = _parseIndirectAt(entry.offset, objectNumber) ??
              _parseScannedHeader(objectNumber);
          if (indirect == null) {
            result = CosNull.instance;
          } else {
            result = indirect.object;
            // strings decrypt with the owning object's key the moment it
            // loads; stream payloads wait for decodeStreamData
            if (_encryption != null && objectNumber != _encryptObjectNumber) {
              _encryption!.decryptObjectGraph(
                  result, objectNumber, indirect.generation);
            }
          }
        case CosXrefEntryType.compressed:
          // objects inside an object stream were decrypted wholesale with
          // the stream itself - never again individually (§7.6.3). An object
          // stream that can't be loaded - a broken file, or a range not yet
          // fetched in a progressive/page-scoped open - leaves the object
          // dangling (CosNull) rather than throwing, mirroring the in-use path
          // above so callers that already tolerate dangling references (forms,
          // annotations) don't fault on a partial buffer.
          CosObject compressed;
          try {
            compressed = _objectStream(entry.streamObjectNumber)
                .objectByNumber(objectNumber, entry.indexInStream);
          } on Exception {
            // A malformed or not-yet-fetched object stream throws various
            // exception types - CosParseException, a filter's FormatException /
            // UnsupportedFilterException, etc. Treat them all as a dangling
            // reference, like the in-use path's parse fallback above.
            compressed = CosNull.instance;
          } on RangeError {
            compressed = CosNull.instance;
          }
          result = compressed;
      }
    } finally {
      _loadingObjects.remove(objectNumber);
    }
    // The CosReference materializes only on this miss path - a warm resolve
    // above returns without allocating one (#522).
    final ref = CosReference(objectNumber, generation);
    // Record the ref every loaded stream was parsed from: its encryption
    // key derives from it, and its presence marks the payload as still the
    // file's original bytes (see [CosStream.sourceRef]).
    if (result is CosStream) result.sourceRef = ref;
    _store(ref, result);
    return result;
  }

  /// Parses the indirect object at xref [offset], or null when the bytes
  /// there are junk or define a different object number.
  CosIndirectObject? _parseIndirectAt(int offset, int objectNumber) {
    final at = offset + _offsetShift;
    // A sparse buffer's holes are zeros, and 0x00 is whitespace: parsing one
    // would skip forward to the next populated byte, however far away that is.
    // Treat the object as missing instead, and bound the parse to the run it
    // starts in so an object that runs off the end of a fetched range cannot
    // walk into the next hole either (a view, not a copy).
    final limit = _populatedEnd(at);
    if (limit < 0) {
      // One line per document, not per object: the interesting fact is that
      // this buffer is being read outside what it holds at all.
      if (!_reportedHoleRead && PdfPerf.enabled) {
        _reportedHoleRead = true;
        PdfPerf.sink?.call('cos hole read refused object=$objectNumber at=$at');
      }
      return null;
    }
    try {
      final parser = CosParser(
          limit == bytes.length
              ? bytes
              : Uint8List.sublistView(bytes, 0, limit),
          offset: at,
          resolver: _resolverFn);
      final indirect = parser.parseIndirectObject();
      return indirect.objectNumber == objectNumber ? indirect : null;
    } on Exception {
      return null;
    } on RangeError {
      return null;
    }
  }

  bool _reportedHoleRead = false;
  late final CosResolver _resolverFn = _resolveRef;

  /// End of the populated run containing [offset], or -1 when it lies in a
  /// hole. A complete buffer answers [bytes].length for every offset.
  int _populatedEnd(int offset) {
    final ranges = _populated;
    if (ranges == null) return bytes.length;
    var lo = 0;
    var hi = (ranges.length >> 1) - 1;
    while (lo <= hi) {
      final mid = (lo + hi) >> 1;
      if (offset < ranges[mid * 2]) {
        hi = mid - 1;
      } else if (offset >= ranges[mid * 2 + 1]) {
        lo = mid + 1;
      } else {
        return ranges[mid * 2 + 1];
      }
    }
    return -1;
  }

  /// Looks [objectNumber] up in the lazily built header scan (the same
  /// scan full recovery uses) - the rescue for xrefs whose offsets lie.
  CosIndirectObject? _parseScannedHeader(int objectNumber) {
    if (_scannedHeaders == null) {
      PdfPerf.event(PdfPerfEvent.objectRescueScanBuilt);
    }
    final headers =
        _scannedHeaders ??= _scanObjectHeaders(bytes, _offsetShift, _populated);
    final entry = headers[objectNumber];
    if (entry == null || entry.type != CosXrefEntryType.inUse) return null;
    final rescued = _parseIndirectAt(entry.offset, objectNumber);
    if (rescued != null) PdfPerf.add(PdfPerfCount.xrefOffsetRescue);
    return rescued;
  }

  /// Follows references until reaching a direct object. Null input and
  /// dangling references resolve to [CosNull.instance].
  CosObject resolve(CosObject? object) {
    var current = object ?? CosNull.instance;
    var guard = 0;
    while (current is CosReference) {
      if (guard++ > 1000) throw CosParseException('reference cycle');
      current = getObject(current.objectNumber, current.generation);
    }
    return current;
  }

  /// Decodes a stream's payload, resolving indirect /Length and /Filter
  /// entries against this document. Encrypted streams decrypt with their
  /// owning object's key before the filters run. See [decodeStream] for
  /// [stopBeforeFilter].
  Uint8List decodeStreamData(CosStream stream, {String? stopBeforeFilter}) {
    if (stopBeforeFilter == null) {
      final lent = _lentStreams;
      if (lent != null) {
        final decoded = lent[stream];
        if (decoded != null) return decoded;
      }
      final hit = _decodedFullCache.remove(stream);
      if (hit != null) {
        _decodedFullCache[stream] = hit; // reinsert as most-recently-used
        return hit;
      }
      final decoded = _decodeStreamUncached(stream, null);
      _cacheDecodedFull(stream, decoded);
      return decoded;
    }
    final key = _DecodedKey(stream, stopBeforeFilter);
    final hit = _decodedFilteredCache.remove(key);
    if (hit != null) {
      _decodedFilteredCache[key] = hit; // reinsert as most-recently-used
      return hit;
    }
    final decoded = _decodeStreamUncached(stream, stopBeforeFilter);
    _cacheDecodedFiltered(key, decoded);
    return decoded;
  }

  Map<CosStream, Uint8List>? _lentStreams;

  /// Runs [body] with [decoded] standing in for [decodeStreamData] of its
  /// streams, and forgets them when it returns.
  ///
  /// For a host that inflated an image's planes natively and wants an ordinary
  /// decoder to read them. Unlike [seedDecodedStreamData] nothing enters the
  /// cache: planes far larger than its budget would evict each other before
  /// they were read, and the everyday streams with them. [decoded] must be
  /// keyed by identity and hold exactly the bytes [decodeStreamData] would
  /// return.
  T withDecodedStreams<T>(
      Map<CosStream, Uint8List> decoded, T Function() body) {
    final outer = _lentStreams;
    _lentStreams = decoded;
    try {
      return body();
    } finally {
      _lentStreams = outer;
    }
  }

  /// Seeds the decoded-stream cache with bytes produced by an equivalent
  /// platform decoder.
  ///
  /// This is an acceleration seam for hosts that can perform part of the PDF
  /// filter pipeline asynchronously or natively (for example a browser
  /// `DecompressionStream`). [decoded] must be exactly the bytes that
  /// [decodeStreamData] would return for the same [stream] and
  /// [stopBeforeFilter]. Supplying different bytes changes document semantics.
  ///
  /// Results above [decodedStreamCacheItemCapBytes] are ignored unless
  /// [allowOversize] is true. The total LRU budget still applies; as with the
  /// ordinary cache, one oversize hot entry may remain resident by itself.
  void seedDecodedStreamData(
    CosStream stream,
    Uint8List decoded, {
    String? stopBeforeFilter,
    bool allowOversize = false,
  }) {
    if (stopBeforeFilter == null) {
      _cacheDecodedFull(stream, decoded, allowOversize: allowOversize);
    } else {
      _cacheDecodedFiltered(
        _DecodedKey(stream, stopBeforeFilter),
        decoded,
        allowOversize: allowOversize,
      );
    }
  }

  /// The decrypt-then-filter-decode work behind [decodeStreamData], without the
  /// cache. Used directly for object streams, whose decoded bytes are already
  /// held (and reused) by [_objectStreams] - caching them again would only pin a
  /// never-re-hit entry against the budget.
  Uint8List _decodeStreamUncached(CosStream stream, String? stopBeforeFilter) {
    var source = stream;
    final handler = _encryption;
    if (handler != null) {
      final owner = stream.sourceRef;
      if (owner != null && handler.streamPayloadIsEncrypted(stream, resolve)) {
        final t0 = PdfPerf.begin();
        source = CosStream(
            stream.dictionary,
            handler.decryptStream(
                stream.rawBytes, owner.objectNumber, owner.generation));
        PdfPerf.end(PdfPerfPhase.streamDecrypt, t0);
      }
    }
    return decodeStream(source,
        resolve: _resolverFn, stopBeforeFilter: stopBeforeFilter);
  }

  /// Takes a platform-seeded full decode when present, otherwise decodes
  /// normally. Object-stream bytes are retained by [_objectStreams] for the
  /// rest of the document lifetime, so removing the seed here avoids keeping
  /// the same potentially-large buffer in both caches.
  Uint8List _decodeObjectStreamData(CosStream stream) {
    final seeded = _decodedFullCache.remove(stream);
    if (seeded != null) {
      _decodedCacheBytes -= seeded.length;
      return seeded;
    }
    return _decodeStreamUncached(stream, null);
  }

  /// Stores a full-decode entry (when `stopBeforeFilter == null`) when small
  /// enough to cache, evicting least-recently-used entries until back within
  /// budget.
  void _cacheDecodedFull(
    CosStream stream,
    Uint8List decoded, {
    bool allowOversize = false,
  }) {
    if (!allowOversize && decoded.length > decodedStreamCacheItemCapBytes) {
      return;
    }
    final replaced = _decodedFullCache.remove(stream);
    if (replaced != null) _decodedCacheBytes -= replaced.length;
    _decodedFullCache[stream] = decoded;
    _decodedCacheBytes += decoded.length;
    while (_decodedCacheBytes > decodedStreamCacheBudgetBytes &&
        _decodedFullCache.length + _decodedFilteredCache.length > 1) {
      if (_decodedFullCache.length > 1 || _decodedFilteredCache.isEmpty) {
        final oldest = _decodedFullCache.keys.first;
        _decodedCacheBytes -= _decodedFullCache.remove(oldest)!.length;
      } else {
        final oldest = _decodedFilteredCache.keys.first;
        _decodedCacheBytes -= _decodedFilteredCache.remove(oldest)!.length;
      }
    }
  }

  /// Stores a `stopBeforeFilter`-qualified entry when small enough to cache.
  void _cacheDecodedFiltered(
    _DecodedKey key,
    Uint8List decoded, {
    bool allowOversize = false,
  }) {
    if (!allowOversize && decoded.length > decodedStreamCacheItemCapBytes) {
      return;
    }
    final replaced = _decodedFilteredCache.remove(key);
    if (replaced != null) _decodedCacheBytes -= replaced.length;
    _decodedFilteredCache[key] = decoded;
    _decodedCacheBytes += decoded.length;
    while (_decodedCacheBytes > decodedStreamCacheBudgetBytes &&
        _decodedFullCache.length + _decodedFilteredCache.length > 1) {
      if (_decodedFilteredCache.length > 1 || _decodedFullCache.isEmpty) {
        final oldest = _decodedFilteredCache.keys.first;
        _decodedCacheBytes -= _decodedFilteredCache.remove(oldest)!.length;
      } else {
        final oldest = _decodedFullCache.keys.first;
        _decodedCacheBytes -= _decodedFullCache.remove(oldest)!.length;
      }
    }
  }

  CosObject _resolveRef(CosReference ref) =>
      getObject(ref.objectNumber, ref.generation);

  _ObjectStream _objectStream(int streamObjectNumber) {
    return _objectStreams.putIfAbsent(streamObjectNumber, () {
      final t0 = PdfPerf.begin();
      try {
        final object = getObject(streamObjectNumber, 0);
        if (object is! CosStream) {
          throw CosParseException(
              'object stream $streamObjectNumber is not a stream');
        }
        final data = _decodeObjectStreamData(object);
        final count = resolve(object.dictionary['N']);
        final first = resolve(object.dictionary['First']);
        if (count is! CosInteger || first is! CosInteger) {
          throw CosParseException(
              'object stream $streamObjectNumber has invalid /N or /First');
        }
        PdfPerf.add(PdfPerfCount.objectStreamsLoaded);
        return _ObjectStream(data, count.value, first.value);
      } finally {
        PdfPerf.end(PdfPerfPhase.objectStreamIndex, t0);
      }
    });
  }

  static int _findHeader(Uint8List bytes) {
    final limit = bytes.length < 1024 ? bytes.length : 1024;
    final index = _indexOf(bytes, '%PDF-', 0, limit);
    if (index < 0) {
      throw CosParseException('not a PDF: missing %PDF- header');
    }
    return index;
  }
}

/// What one [CosDocument.applyIncrementalUpdate] replaced, so
/// [CosDocument.rollbackTo] can put it back.
class _AppliedUpdate {
  _AppliedUpdate({
    required this.length,
    required this.startXref,
    required this.trailer,
    required this.previous,
    required this.populatedLength,
    required this.populatedEnd,
  });

  /// The document's byte length before the update: the revision it undoes to.
  final int length;
  final int startXref;
  final CosDictionary trailer;

  /// The xref entry each redefined object number had, null when it had none.
  final Map<int, CosXrefEntry?> previous;

  /// The populated-range list's length and last value (for a sparse buffer).
  final int populatedLength;
  final int populatedEnd;
}

/// Key for the decoded-stream cache: a [CosStream] by identity plus the
/// `stopBeforeFilter` argument (the same stream decodes to different bytes when
/// asked to stop before its final filter - e.g. a DCT image kept JPEG-encoded).
class _DecodedKey {
  _DecodedKey(this.stream, this.stopBeforeFilter);

  final CosStream stream;
  final String? stopBeforeFilter;

  @override
  bool operator ==(Object other) =>
      other is _DecodedKey &&
      identical(other.stream, stream) &&
      other.stopBeforeFilter == stopBeforeFilter;

  @override
  int get hashCode => Object.hash(identityHashCode(stream), stopBeforeFilter);
}

/// A decoded /Type /ObjStm: many small objects packed into one stream.
class _ObjectStream {
  _ObjectStream(this.data, int count, this.first) {
    final parser = CosParser(data);
    for (var i = 0; i < count; i++) {
      try {
        _index.add((parser.expectInteger(), parser.expectInteger()));
      } on CosParseException {
        // A truncated or malformed header stops the index here; the pairs
        // parsed so far stay usable (real-world files are lenient on
        // input). Recovery keeps the leading compressed objects, and
        // objectByNumber only fails to find the ones that never parsed.
        break;
      }
    }
  }

  final Uint8List data;

  /// Offset of the first object, relative to the decoded data.
  final int first;

  /// (object number, relative offset) pairs from the stream header.
  final List<(int, int)> _index = [];

  /// The parsed (object number, relative offset) pairs, in stream order.
  /// Recovery reuses this so the header wire-format is parsed in exactly
  /// one place (see [CosDocument._recover]).
  List<(int, int)> get index => List.unmodifiable(_index);

  CosObject objectByNumber(int objectNumber, int hintIndex) {
    var entry = hintIndex >= 0 &&
            hintIndex < _index.length &&
            _index[hintIndex].$1 == objectNumber
        ? _index[hintIndex]
        : null;
    if (entry == null) {
      // the xref's index hint was wrong; fall back to a number lookup
      for (final candidate in _index) {
        if (candidate.$1 == objectNumber) {
          entry = candidate;
          break;
        }
      }
    }
    if (entry == null) {
      throw CosParseException(
          'object $objectNumber not found in its object stream');
    }
    return CosParser(data, offset: first + entry.$2).parseObject();
  }
}

int _indexOf(Uint8List bytes, String pattern, int from, [int? limit]) {
  final end = (limit ?? bytes.length) - pattern.length;
  for (var p = from; p <= end; p++) {
    var match = true;
    for (var i = 0; i < pattern.length; i++) {
      if (bytes[p + i] != pattern.codeUnitAt(i)) {
        match = false;
        break;
      }
    }
    if (match) return p;
  }
  return -1;
}
