import 'progress_manifest.dart';

import 'dart:convert';
import 'dart:io';

import 'sketch_store.dart';

String progressFrameName(int id) =>
    'frame-${id.toString().padLeft(6, '0')}.json';
final progressFramePattern = RegExp(r'^frame-([0-9]{6,})\.json$');

/// A compaction publishes its retained prefix atomically before deleting files.
/// Appended frames after that checkpoint are contiguous, as in old recordings.
/// Ignore obsolete files left behind by a crash, but never silently skip damage.
({List<int> ids, bool missing}) progressFrames(Directory dir, Set<int> files) {
  final marker = File('${dir.path}/retained.json');
  final ids = <int>[];
  if (marker.existsSync()) {
    final saved = jsonDecode(marker.readAsStringSync());
    if (saved is! List || saved.isEmpty || saved.first != 0) {
      throw const FormatException('Invalid progress index.');
    }
    for (final id in saved) {
      if (id is! int || (ids.isNotEmpty && id <= ids.last)) {
        throw const FormatException('Invalid progress order.');
      }
      if (!files.contains(id)) return (ids: ids, missing: true);
      ids.add(id);
    }
  }
  var next = ids.isEmpty ? 0 : ids.last + 1;
  while (files.contains(next)) {
    ids.add(next++);
  }
  return (ids: ids, missing: files.any((id) => id >= next));
}

typedef ArchiveCut = ({String path, List<int> ids, int budget, int limit});

/// Run under the recording writer lock, off the UI isolate. Thin the densest
/// intervals first by doubling the stride in original action numbers. This
/// keeps early work spread through the replay instead of repeatedly halving it.
({List<int> ids, int bytes}) compactProgress(ArchiveCut input) {
  final dir = Directory(input.path);
  final last = input.ids.last;
  var kept = input.ids;
  var stride = 1;
  final blobs = Directory('${dir.path}/current.tiles');
  final sizes = <String, int>{};
  for (final file in blobs.listSync(followLinks: false).whereType<File>()) {
    sizes[file.uri.pathSegments.last] = file.lengthSync();
  }
  final used = <String>{};
  var bytes = 0;
  int measure(Iterable<int> steps) {
    used.clear();
    bytes = 0;
    for (final id in steps) {
      final file = File('${dir.path}/${progressFrameName(id)}');
      bytes += file.lengthSync();
      final manifest = decodeProgressManifest(file.readAsBytesSync());
      for (final name in SketchStore.manifestReferences(manifest)) {
        if (used.add(name)) {
          final size = sizes[name];
          if (size == null)
            throw const FormatException('Missing recording pixels.');
          bytes += size;
        }
      }
    }
    return bytes;
  }

  // A large shared image may already cost more than 75% of the target.
  // Reserve headroom only from the space available for intermediate edits.
  final baseline = measure([0, last]);
  final target = baseline + (input.budget - baseline) * 3 ~/ 4;
  while (kept.length > 2) {
    stride *= 2;
    final next = kept.where((id) => id == last || id % stride == 0).toList();
    if (next.length == kept.length) continue;
    kept = next;
    if (measure(kept) <= target && kept.length <= input.limit * 3 ~/ 4) {
      break;
    }
  }

  final marker = File('${dir.path}/retained.json');
  File('${marker.path}.tmp')
    ..writeAsStringSync(jsonEncode(kept), flush: true)
    ..renameSync(marker.path);
  final retain = kept.toSet();
  for (final id in input.ids) {
    if (!retain.contains(id))
      File('${dir.path}/${progressFrameName(id)}').deleteSync();
  }
  final valid = RegExp(r'^[0-9a-f]{24}-[0-9]+\.(?:z|photo)$');
  for (final name in sizes.keys) {
    if (!used.contains(name) && valid.hasMatch(name))
      File('${blobs.path}/$name').deleteSync();
  }
  return (ids: kept, bytes: bytes);
}
