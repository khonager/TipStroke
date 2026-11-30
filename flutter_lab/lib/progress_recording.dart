import 'dart:io';
import 'sketch.dart';
import 'sketch_store.dart';

class ProgressRecording {
  ProgressRecording(
    this.directory, {
    this.budget = 32 * 1024 * 1024,
    this.queueBudget = 128 * 1024 * 1024,
    this.actionLimit = 30000,
  }) : store = SketchStore(
         File('${directory.path}/current'),
         retainVersions: true,
       );
  final Directory directory;
  final SketchStore store;
  final int budget, queueBudget, actionLimit;
  int _width = 0,
      _height = 0,
      count = 0,
      bytes = 0,
      _queued = 0,
      _pendingBytes = 0;
  String? stopped;
  Future<void> _tail = Future.value();
  Future<void> get drained => _tail;
  File _frame(int i) =>
      File('${directory.path}/frame-${i.toString().padLeft(6, '0')}.json');

  Future<void> open(Sketch doc, {bool createBaseline = true}) async {
    await directory.create(recursive: true);
    await store.resumeArchive();
    final reason = File('${directory.path}/stopped.txt');
    if (await reason.exists()) stopped = await reason.readAsString();
    await for (final entity in directory.list(
      recursive: true,
      followLinks: false,
    )) {
      if (entity is! File) continue;
      final name = entity.uri.pathSegments.last;
      if (RegExp(r'^frame-\d{6}\.json$').hasMatch(name)) {
        count++;
        bytes += await entity.length();
      } else if (name.endsWith('.z') || name.endsWith('.photo')) {
        bytes += await entity.length();
      }
    }
    _width = doc.width;
    _height = doc.height;
    if (count > 0) {
      // Only the manifest header is needed to enforce the native resize stop.
      final prior = await _frame(count - 1).readAsString();
      final m = RegExp(r'"width":(\d+),"height":(\d+)').firstMatch(prior);
      if (m != null) {
        _width = int.parse(m[1]!);
        _height = int.parse(m[2]!);
      }
    } else if (stopped == null && createBaseline) {
      capture(doc);
    }
  }

  Future<void> _persistReason() async {
    final f = File('${directory.path}/stopped.txt');
    await f.writeAsString(stopped!, flush: true);
  }

  void _stop(String reason) {
    stopped ??= reason;
    _tail = _tail.then((_) => _persistReason()).catchError((Object _) {});
  }

  void capture(Sketch doc) {
    if (stopped != null) return;
    if (doc.width != _width || doc.height != _height) {
      _stop('Recording stopped when the canvas was resized.');
      return;
    }
    if (count + _queued >= actionLimit) {
      _stop('Recording reached its action limit.');
      return;
    }
    final original = doc.snapshotForDisk();
    // Replay captures the visible timeline frame. Other cels belong to the editable drawing.
    final image = SketchDiskImage(
      original.width,
      original.height,
      original.active,
      [
        for (final l in original.layers)
          SketchDiskLayer(l.metadata, l.tiles, photoBytes: l.photoBytes),
      ],
      backgroundColor: original.backgroundColor,
      backgroundOpacity: original.backgroundOpacity,
    );
    final weight = image.layers.fold<int>(
      1024,
      (n, l) =>
          n +
          l.tiles.length * Sketch.tilePixels * 4 +
          (l.photoBytes?.length ?? 0),
    );
    if (_pendingBytes + weight > queueBudget) {
      _stop('Recording reached its encoding queue limit.');
      return;
    }
    _queued++;
    _pendingBytes += weight;
    _tail = _tail
        .then((_) async {
          if (_encodeFailed) return;
          try {
            final added = await store.saveCaptured(image, budget - bytes);
            final frame = _frame(count);
            final temp = await store.file.copy('${frame.path}.tmp');
            await temp.rename(frame.path);
            count++;
            bytes += added;
          } catch (e) {
            _encodeFailed = true;
            stopped = e is FormatException
                ? e.message
                : 'Recording stopped because it could not be saved.';
            try {
              await _persistReason();
            } on FileSystemException {
              /* Artwork remains independently saved. */
            }
          }
        })
        .whenComplete(() {
          _queued--;
          _pendingBytes -= weight;
        });
  }

  bool _encodeFailed = false;
  int get width => _width;
  int get height => _height;

  Future<Sketch> frame(int index) async {
    if (index < 0 || index >= count)
      throw RangeError.index(index, this, 'frame', null, count);
    final doc = Sketch();
    // Use a separate reader to keep the writer's known revision and identity cache intact.
    await SketchStore(
      store.file,
      retainVersions: true,
    ).readVersion(doc, _frame(index));
    return doc;
  }
}
