import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'pdf_cache_key.dart';
import 'pdf_cache_policy.dart';

bool get canManageCachedPdfs => false;
Future<PdfCacheUsage?> cachedPdfUsage() async => null;
Future<bool> clearCachedPdfs() async => false;

/// Whether opened PDFs should be snapshotted for later reopening on this
/// platform. Desktop picks keep their real paths. Pathless OCR results opt
/// into this same private cache explicitly on desktop.
bool get canCacheRecentPdfs =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS);

const _cacheDirName = 'recent_pdfs';

Future<Directory> _cacheDir({bool create = false}) async {
  final base = await getApplicationSupportDirectory();
  final dir = Directory('${base.path}/$_cacheDirName');
  if (create) await dir.create(recursive: true);
  return dir;
}

/// Copies [bytes] into the app's private store and returns the absolute path,
/// or null when caching isn't enabled for the bytes being stored, or on failure.
///
/// The filename is a content hash, so reopening or re-picking the same document
/// reuses one file instead of piling up copies - and the same bytes always map
/// to the same Recent identity.
Future<String?> cacheOpenedPdf(
  Uint8List bytes, {
  bool ocrResult = false,
}) async {
  if (!canCacheRecentPdfs && !ocrResult) return null;
  try {
    final dir = await _cacheDir(create: true);
    final digest = pdfContentKey(bytes);
    final file = File('${dir.path}/$digest.pdf');
    if (!await file.exists()) {
      // Never publish a partial PDF under the durable content key.
      final pending = await dir.createTemp('.writing-');
      try {
        final temporary = File('${pending.path}/snapshot');
        await temporary.writeAsBytes(bytes, flush: true);
        await temporary.rename(file.path);
      } finally {
        await pending.delete(recursive: true);
      }
    }
    return file.path;
  } catch (_) {
    return null;
  }
}

/// Re-anchors a snapshot [cacheKey] recorded by an earlier install onto the
/// current private store, returning the live path when the snapshot is there
/// and null otherwise (including keys that aren't snapshot paths at all).
///
/// Keys are absolute paths, and iOS moves the app's data container to a new
/// `.../Application/<UUID>/` on every app update: the files come along, but a
/// path saved before the update names a directory that no longer exists. The
/// snapshot's file name (its content hash) is the stable part, so look it up
/// under today's store.
Future<String?> resolveCachedPdfKey(String cacheKey) async {
  final path = cacheKey.replaceAll(r'\', '/');
  final marker = '/$_cacheDirName/';
  final at = path.lastIndexOf(marker);
  if (at < 0) return null;
  final name = path.substring(at + marker.length);
  if (!_snapshotName.hasMatch(name)) return null;
  try {
    final file = File('${(await _cacheDir()).path}/$name');
    return await file.exists() ? file.path : null;
  } catch (_) {
    return null;
  }
}

/// Native reopens a snapshot straight from its filesystem [cacheKey] (a real
/// path) via `readPdfAtPath`, so there's nothing to read back through the store
/// here. Only the web store, whose keys aren't filesystem paths, needs this.
Future<Uint8List?> readCachedPdf(String cacheKey) async => null;

/// Deletes cached copies no longer referenced by [keep] (the cache paths still
/// held by Recent entries), so the store can't grow without bound as entries
/// roll off the capped list.
///
/// Matches by file name, not full path: a key saved before an iOS app update
/// still names the snapshot (see [resolveCachedPdfKey]), and comparing paths
/// would delete every snapshot the moment the container moved.
Future<Set<String>?> pruneCachedPdfs(Set<String> keep) async {
  final keepNames = {for (final key in keep) _fileName(key)};
  try {
    final dir = await _cacheDir();
    if (!await dir.exists()) return null;
    await for (final entry in dir.list(followLinks: false)) {
      if (entry is File &&
          _snapshotName.hasMatch(_fileName(entry.path)) &&
          !keepNames.contains(_fileName(entry.path))) {
        try {
          // Another desktop window can be adding this snapshot to Recent
          // files right now. Give in-flight writes time to become visible.
          if (!canCacheRecentPdfs &&
              DateTime.now().difference(await entry.lastModified()) <
                  const Duration(hours: 1)) {
            continue;
          }
          await entry.delete();
        } catch (_) {
          // Best-effort cleanup - a locked/racing file just survives.
        }
      }
    }
  } catch (_) {
    // No writable store - nothing to prune.
  }
  return null;
}

/// A file this store may own: any visible `*.pdf` directly in the store.
/// Deliberately not the current content-key shape (`<length>_<sha1>.pdf`):
/// snapshots written under an earlier key scheme must still re-anchor after
/// an iOS container move and still be pruned once nothing refers to them.
/// In-flight writes live in hidden `.writing-*` directories, never here.
final _snapshotName = RegExp(r'^[^/.][^/]*\.pdf$');

String _fileName(String path) => path.replaceAll(r'\', '/').split('/').last;
