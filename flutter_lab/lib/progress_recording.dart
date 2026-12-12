import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/foundation.dart'
    show compute, defaultTargetPlatform, TargetPlatform;
import 'package:flutter/services.dart' show MethodChannel;
import 'sketch.dart';
import 'apple_progress.dart';
import 'android_progress.dart';
import 'native_replay_files.dart';
import 'sketch_store.dart';

// Run the directory traversal and file size queries together off the UI isolate.
({int frames, int bytes, String? issue, int? width, int? height})
_recordingInventory(String path) {
  final frameName = RegExp(r'^frame-(\d{6})\.json$');
  final root = Directory(path).uri;
  final indices = <int>{};
  var bytes = 0;
  for (final entry in Directory(
    path,
  ).listSync(recursive: true, followLinks: false)) {
    if (entry is! File) continue;
    final name = entry.uri.pathSegments.last;
    final match = frameName.firstMatch(name);
    if (match != null && entry.parent.uri == root) {
      indices.add(int.parse(match[1]!));
    } else if (!name.endsWith('.z') && !name.endsWith('.photo')) {
      continue;
    }
    bytes += entry.lengthSync();
  }
  var frames = 0;
  while (indices.contains(frames)) {
    frames++;
  }
  int? width, height;
  String? issue = frames == indices.length
      ? null
      : 'Recording stopped because a saved step is missing.';
  if (frames > 0) {
    final last = File(
      '$path/frame-${(frames - 1).toString().padLeft(6, '0')}.json',
    );
    final input = last.openSync();
    try {
      // Width and height precede layer data in manifests written by SketchStore.
      final header = String.fromCharCodes(input.readSync(256));
      final dimensions = RegExp(
        r'^\{"format":"tipstroke\.tiles","version":1,"revision":"[0-9a-f]+","width":(\d+),"height":(\d+),',
      ).firstMatch(header);
      if (dimensions != null) {
        width = int.parse(dimensions[1]!);
        height = int.parse(dimensions[2]!);
      } else {
        final manifest = jsonDecode(last.readAsStringSync());
        if (manifest case {
          'width': final int w,
          'height': final int h,
        } when w > 0 && h > 0) {
          width = w;
          height = h;
        } else {
          throw const FormatException('Invalid recorded canvas size');
        }
      }
    } on FormatException {
      frames--;
      issue = 'Recording stopped because its last saved step is damaged.';
    } finally {
      input.closeSync();
    }
  }
  return (
    frames: frames,
    bytes: bytes,
    issue: issue,
    width: width,
    height: height,
  );
}

class ProgressRecording {
  static const framesPerSecond = 12;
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
      _localCount = 0,
      bytes = 0,
      _queued = 0,
      _pendingBytes = 0;
  AppleProgress? _original;
  AndroidProgress? _android;
  AndroidProgress? androidSource(int index) =>
      index >= 0 && index < (_android?.count ?? 0) ? _android : null;
  Future<void> closePlayback() async {
    await _android?.close();
  }

  String? originalIssue;
  int get replayBytes => bytes + (_original?.bytes ?? _android?.bytes ?? 0);
  int get count => _localCount + (_original?.count ?? _android?.count ?? 0);
  String? stopped;
  Future<void> _tail = Future.value();
  Future<void> get drained => _tail;
  File _frame(int i) =>
      File('${directory.path}/frame-${i.toString().padLeft(6, '0')}.json');

  Future<void> open(Sketch doc) async {
    await directory.create(recursive: true);
    await store.resumeArchive();
    _width = doc.width;
    _height = doc.height;
    await _openOriginal();
    final newIssue = await _readInventory();
    if (newIssue) await _persistReason();
    final resumeResize = stopped == _resizeStop;
    if (resumeResize) {
      await File('${directory.path}/stopped.txt').delete();
      stopped = null;
    }
    if (stopped == null && (_localCount == 0 || resumeResize ||
        _width != doc.width || _height != doc.height)) capture(doc);
  }

  /// Completed recording steps are independent of the writer’s current manifest.
  Future<void> openForReplay() async {
    await prepareOriginalPlayback();
    if (await directory.exists()) await _readInventory();
  }

  Future<void> prepareOriginalPlayback() => _openOriginal(convertAndroid: true);

  Future<void> _openOriginal({bool convertAndroid = false}) async {
    try {
      if (_original != null || _android != null) return;
      final project = directory.parent;
      final retained = Directory('${project.path}/$nativeReplayFolder');
      AppleProgress? original;
      String? issue;
      try {
        original = await AppleProgress.open(Directory('${retained.path}/ios-progress'));
        if (original?.count == 0) original = null;
      } on FormatException {
        issue = 'Earlier drawing progress could not be opened.';
      }
      if (original == null &&
          convertAndroid &&
          defaultTargetPlatform == TargetPlatform.iOS &&
          (await File('${retained.path}/process.tsr').exists() ||
              await File('${retained.path}/process-portable.tsr').exists())) {
        await const MethodChannel(
          'dev.tipstroke/legacy-gallery',
        ).invokeMethod<bool>('prepareAndroidReplay', project.path);
        original = await AppleProgress.open(
          Directory('${project.path}/android-replay-cache-v1'),
        );
      }
      if (original == null &&
          convertAndroid &&
          defaultTargetPlatform == TargetPlatform.android) {
        _android = await AndroidProgress.open(retained);
      }
      originalIssue = _android?.note ?? (original == null && _android == null ? issue : null);
      _original = original;
      if (_width == 0) {
        _width = original?.width ?? _android?.width ?? 0;
        _height = original?.height ?? _android?.height ?? 0;
      }
    } on Exception {
      originalIssue = 'Earlier drawing progress could not be opened.';
    }
  }

  static const _resizeStop = 'Recording stopped when the canvas was resized.';

  Future<bool> _readInventory() async {
    final reason = File('${directory.path}/stopped.txt');
    if (await reason.exists()) stopped = await reason.readAsString();
    final inventory = await compute(_recordingInventory, directory.path);
    _localCount = inventory.frames;
    bytes = inventory.bytes;
    _width = inventory.width ?? _width;
    _height = inventory.height ?? _height;
    if (inventory.issue == null || (stopped != null && stopped != _resizeStop)) return false;
    stopped = inventory.issue;
    return true;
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
    if (_localCount + _queued >= actionLimit) {
      _stop('Recording reached its action limit.');
      return;
    }
    final image = doc.snapshotForDisk(currentFrameOnly: true);
    // Stroke snapshots share unchanged copy-on-write tile buffers. Charge a
    // buffer once until the last queued frame that references it is written.
    final buffers = Set<TypedData>.identity();
    var metadataBytes = 1024;
    for (final layer in image.layers) {
      buffers.addAll(layer.tiles.values);
      buffers.addAll(layer.maskBytes.values);
      if (layer.photoBytes case final photo?) buffers.add(photo);
      metadataBytes += 256 + 64 * (layer.tiles.length + layer.maskBytes.length);
    }
    var addedBytes = metadataBytes;
    for (final buffer in buffers) {
      if (!_bufferOwners.containsKey(buffer))
        addedBytes += buffer.lengthInBytes;
    }
    if (_pendingBytes + addedBytes > queueBudget) {
      _stop('Recording reached its encoding queue limit.');
      return;
    }
    for (final buffer in buffers) {
      _bufferOwners.update(buffer, (n) => n + 1, ifAbsent: () => 1);
    }
    _queued++;
    _pendingBytes += addedBytes;
    _tail = _tail
        .then((_) async {
          if (_encodeFailed) return;
          try {
            final added = await store.saveCaptured(image, budget - bytes);
            final frame = _frame(_localCount);
            final temp = await store.file.copy('${frame.path}.tmp');
            await temp.rename(frame.path);
            _width = image.width;
            _height = image.height;
            _localCount++;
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
          _pendingBytes -= metadataBytes;
          for (final buffer in buffers) {
            final owners = _bufferOwners[buffer]!;
            if (owners == 1) {
              _bufferOwners.remove(buffer);
              _pendingBytes -= buffer.lengthInBytes;
            } else {
              _bufferOwners[buffer] = owners - 1;
            }
          }
        });
  }

  final _bufferOwners = Map<TypedData, int>.identity();
  bool _encodeFailed = false;
  int get width => _width;
  int get height => _height;

  Future<Sketch> frame(int index) async {
    if (index < 0 || index >= count)
      throw RangeError.index(index, this, 'frame', null, count);
    final android = androidSource(index);
    if (android != null) return android.frame(index);
    final prefix = _original?.count ?? _android?.count ?? 0;
    if (index < prefix) return _original!.frame(index);
    final doc = Sketch();
    // Use a separate reader to keep the writer's known revision and identity cache intact.
    await SketchStore(
      store.file,
      retainVersions: true,
    ).readVersion(doc, _frame(index - prefix));
    return doc;
  }
}
