import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Rect;

import 'package:archive/archive.dart' show getCrc32;

import 'world_book.dart';

enum WorldExportMode { keepPigment, recomputeWatercolor }

/// Publishes one self-contained export into an exclusive child directory
/// of an existing, app-private workspace. No caller-supplied file is opened
/// for writing. A killed process may leave an unpublished .part, which has
/// no effect on another export or on loading the original document.
extension WorldRegionExport on WorldBook {
  /// [check] can throw to cancel up to the final publication point.
  /// For documents already painting, start at the next settled revision.
  /// Abort a concurrent edit rather than mixing old and new export tiles.
  Future<File> exportRegion(
    Directory location,
    Rect area,
    int density, {
    WorldExportMode mode = WorldExportMode.keepPigment,
    double pixelDensity = 1,
    void Function()? check,
    WorldExportProgress? progress,
  }) async {
    if (density < 1 || area.isEmpty || !area.isFinite) {
      throw ArgumentError('Invalid export region');
    }
    if (!pixelDensity.isFinite ||
        pixelDensity <= 0 ||
        (!adaptive && pixelDensity != 1))
      throw ArgumentError.value(pixelDensity);
    if (adaptive && mode != WorldExportMode.keepPigment)
      throw UnsupportedError('Adaptive drawings preserve captured washes');
    final scale = density * pixelDensity;
    int dimension(double extent) {
      final pixels = extent * scale;
      if (!pixels.isFinite || pixels <= 0 || pixels > 0x7fffffff) {
        throw RangeError('Region exceeds PNG dimensions');
      }
      return pixels.ceil();
    }

    final w = dimension(area.width), h = dimension(area.height);
    if (progress != null && (progress.width != w || progress.height != h)) {
      throw ArgumentError('Export progress dimensions must match the PNG');
    }
    check?.call();
    await settled;
    final start = revision;
    void guard() {
      check?.call();
      if (isClosed || busy || revision != start) {
        throw StateError('Drawing changed during export');
      }
    }

    guard();
    final folder = await location.createTemp('world-');
    final part = File.fromUri(folder.uri.resolve('.region.part'));
    final target = File.fromUri(folder.uri.resolve('region.png'));
    var owned = false;
    try {
      guard();
      await part.create(exclusive: true);
      owned = true;
      final sink = part.openWrite();
      // The IO service may report an open/write error while the first paint
      // dependency is still being computed. Always observe it, even then.
      sink.done.ignore();
      try {
        if (mode == WorldExportMode.keepPigment) {
          await export(sink, area, scale, check: guard, progress: progress);
        } else {
          await exportProof(
            sink,
            area,
            density,
            check: guard,
            progress: progress,
          );
        }
        await sink.flush();
      } finally {
        await sink.close();
      }
      guard();
      progress?.phase = WorldExportPhase.verifying;
      await _verifyPng(part, w, h, guard);
      guard();
      // No asynchronous gap after this check. The directory is private to
      // this job. Even a pre-existing broken symlink must not be replaced.
      if (FileSystemEntity.typeSync(target.path, followLinks: false) !=
          FileSystemEntityType.notFound) {
        throw FileSystemException('Export destination exists', target.path);
      }
      return part.renameSync(target.path);
    } catch (_) {
      // Never recursively remove the folder or erase an unrelated file.
      if (owned) {
        try {
          await part.delete();
        } on FileSystemException {
          // A missing or busy scratch file doesn't change the original error.
        }
      }
      try {
        await folder.delete();
      } on FileSystemException {
        // Leave a nonempty staging directory intact.
      }
      rethrow;
    }
  }
}

// Reopen the exact file, flush data to storage, then validate this writer's
// signature, dimensions, chunk order, payload checksums and terminal length.
// Validation is bounded independently of output dimensions and does not
// allocate a decoded PNG. This is intentionally not a general PNG reader.
Future<void> _verifyPng(File part, int w, int h, void Function() check) async {
  final f = await part.open(mode: FileMode.append);
  try {
    await f.flush();
    await f.setPosition(0);
    final scratch = Uint8List(65536);
    Future<Uint8List> read(int n) async {
      int p = 0;
      while (p < n) {
        final chunk = await f.readInto(scratch, p, n);
        if (chunk == 0) throw const FormatException('Truncated PNG');
        p += chunk;
      }
      return Uint8List.sublistView(scratch, 0, n);
    }

    final data = ByteData.sublistView(scratch);
    await read(8);
    if (data.getUint32(0) != 0x89504e47 || data.getUint32(4) != 0x0d0a1a0a) {
      throw const FormatException('Invalid PNG signature');
    }
    var header = false, payload = false;
    while (true) {
      check();
      await read(8);
      final n = data.getUint32(0), type = data.getUint32(4);
      var crc = getCrc32(Uint8List.sublistView(scratch, 4, 8));
      if (!header) {
        if (type != 0x49484452 || n != 13) {
          throw const FormatException('Missing PNG header');
        }
        crc = getCrc32(await read(n), crc);
        if (data.getUint32(0) != w ||
            data.getUint32(4) != h ||
            data.getUint32(8) != 0x08060000 ||
            data.getUint8(12) != 0) {
          throw const FormatException('Unexpected PNG header fields');
        }
        header = true;
      } else if (type == 0x49444154 && n <= 0x7fffffff) {
        payload |= n > 0;
        for (int left = n; left > 0; left -= scratch.length) {
          check();
          crc = getCrc32(await read(math.min(left, scratch.length)), crc);
        }
      } else if (!(type == 0x49454e44 && n == 0 && payload)) {
        throw const FormatException('Unexpected PNG chunk');
      }
      await read(4);
      if (data.getUint32(0) != crc) {
        throw const FormatException('Invalid PNG checksum');
      }
      if (type == 0x49454e44) break;
    }
    if (await f.readByte() != -1) {
      throw const FormatException('Trailing bytes after PNG');
    }
  } finally {
    await f.close();
  }
}
