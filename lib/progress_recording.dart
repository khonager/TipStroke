import 'progress_manifest.dart';

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart'
    show compute, defaultTargetPlatform, TargetPlatform, ValueNotifier;
import 'package:flutter/services.dart' show MethodChannel;

import 'sketch.dart';
import 'progress_archive.dart';
import 'progress_settings.dart';
import 'apple_progress.dart';
import 'android_progress.dart';
import 'native_replay_files.dart';
import 'sketch_store.dart';

// Run the directory traversal and file size queries together off the UI isolate.
({List<int> ids, int bytes, String? issue, int? width, int? height})
_recordingInventory(String path) {
  final root = Directory(path).uri;
  final indices = <int>{};
  var bytes = 0;
  for (final entry in Directory(
    path,
  ).listSync(recursive: true, followLinks: false)) {
    if (entry is! File) continue;
    final name = entry.uri.pathSegments.last;
    final match = progressFramePattern.firstMatch(name);
    if (match != null && entry.parent.uri == root) {
      indices.add(int.parse(match[1]!));
    } else if (!name.endsWith('.z') && !name.endsWith('.photo')) {
      continue;
    }
    bytes += entry.lengthSync();
  }
  final frames = progressFrames(Directory(path), indices);
  final ids = frames.ids;
  int? width, height;
  String? issue = frames.missing
      ? 'Recording stopped because a saved step is missing.'
      : null;
  if (ids.isNotEmpty) {
    final last = File('$path/${progressFrameName(ids.last)}');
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
        final manifest = decodeProgressManifest(last.readAsBytesSync());
        if (manifest case {'width': final int w, 'height': final int h}
            when w > 0 && h > 0) {
          width = w;
          height = h;
        } else {
          throw const FormatException('Invalid recorded canvas size');
        }
      }
    } on FormatException {
      ids.removeLast();
      issue = 'Recording stopped because its last saved step is damaged.';
    } finally {
      input.closeSync();
    }
  }
  return (ids: ids, bytes: bytes, issue: issue, width: width, height: height);
}

class ProgressRecording {
  static const framesPerSecond = 12;
  ProgressRecording(
    this.directory, {
    this.settingsRoot,
    int? budget,
    this.queueBudget = 128 * 1024 * 1024,
    int? actionLimit,
  }) : _sample = budget != null || actionLimit != null,
       budget = budget ?? 32 * 1024 * 1024,
       actionLimit = actionLimit ?? 30000,
       store = SketchStore(
         File('${directory.path}/current'),
         retainVersions: true,
       );
  final Directory directory;
  final Directory? settingsRoot;
  // Only callers explicitly requesting the old sampling algorithm use it.
  final bool _sample;
  final warning = ValueNotifier(false);
  ProgressSettings defaults = const ProgressSettings();
  ProgressSettings settings = const ProgressSettings();
  int get limitMB => settings.limitMB ?? defaults.limitMB ?? 0;
  int get warnMB =>
      settings.warnMB ?? defaults.warnMB ?? ProgressSettings.defaultWarning;
  bool get disabled => limitMB == ProgressSettings.off;
  bool get atLimit =>
      limitMB > 0 && replayBytes >= limitMB * ProgressSettings.mb;
  bool get paused => disabled || atLimit;

  void _updateWarning() {
    warning.value =
        !disabled &&
        (atLimit ||
            (replayBytes >= warnMB * ProgressSettings.mb &&
                replayBytes >= settings.remindAt));
  }

  Future<void> reloadSettings() async {
    if (settingsRoot case final root?)
      defaults = await ProgressSettings.read(root);
    settings = await ProgressSettings.read(directory, drawing: true);
    _updateWarning();
  }

  Future<void> configure(ProgressSettings value) async {
    await value.save(directory);
    settings = value;
    _updateWarning();
  }

  Future<void> dismissWarning() => configure(
    ProgressSettings(
      limitMB: settings.limitMB,
      warnMB: settings.warnMB,
      remindAt: replayBytes * 2,
    ),
  );

  final SketchStore store;
  final int budget, queueBudget, actionLimit;
  int _width = 0, _height = 0, bytes = 0, _queued = 0, _pendingBytes = 0;
  AppleProgress? _original;
  AndroidProgress? _android;
  AndroidProgress? androidSource(int index) =>
      index >= 0 && index < (_android?.count ?? 0) ? _android : null;
  // Closing the replay dialog must not close an in-flight native frame reader.
  int _exportReaders = 0;
  bool _closeRequested = false;
  void holdForExport() => _exportReaders++;
  Future<void> releaseExport() async {
    _exportReaders--;
    if (_closeRequested) await closePlayback();
  }

  Future<void> closePlayback() async {
    _closeRequested = true;
    if (_exportReaders == 0) await _android?.close();
  }

  String? originalIssue;
  int get replayBytes => bytes + (_original?.bytes ?? _android?.bytes ?? 0);
  int get count => _ids.length + (_original?.count ?? _android?.count ?? 0);
  String? stopped;
  Future<void> _tail = Future.value();
  Future<void> get drained async {
    while (true) {
      final pending = _tail;
      await pending;
      if (identical(pending, _tail)) return;
    }
  }

  List<int> _ids = [];
  bool get sampled => _ids.isNotEmpty && _ids.last + 1 > _ids.length;
  File _frame(int id) => File('${directory.path}/${progressFrameName(id)}');
  File get _setting => File('${directory.path}/unlimited');
  bool _unlimited = false;
  bool get unlimited => _sample ? _unlimited : limitMB == 0;

  Future<void> setUnlimited(bool value) async {
    if (!_sample) {
      return configure(
        ProgressSettings(limitMB: value ? 0 : warnMB, warnMB: settings.warnMB),
      );
    }
    if (value == _unlimited) return;
    if (value) {
      await _setting.create(recursive: true);
    } else if (await _setting.exists()) {
      await _setting.delete();
    }
    _unlimited = value;
  }

  Future<void> open(Sketch doc) async {
    await directory.create(recursive: true);
    await store.resumeArchive();
    _width = doc.width;
    _height = doc.height;
    await _openOriginal();
    final newIssue = await _readInventory();
    if (newIssue) await _persistReason();
    final resume = const {
      _resizeStop,
      'Recording reached its action limit.',
      'Recording reached its storage limit.',
      'Recording reached its encoding queue limit.',
    }.contains(stopped);
    if (resume) {
      stopped = null;
      _resumePending = true;
      capture(doc);
      return;
    }
    if (stopped == null &&
        (_ids.isEmpty || _width != doc.width || _height != doc.height))
      capture(doc);
  }

  /// Completed recording steps are independent of the writer’s current manifest.
  Future<void> openForReplay() async {
    await prepareOriginalPlayback();
    if (await directory.exists()) await _readInventory();
  }

  Future<void> prepareOriginalPlayback() async {
    _closeRequested = false;
    await _openOriginal(convertAndroid: true);
    _updateWarning();
  }

  Future<void> _openOriginal({bool convertAndroid = false}) async {
    try {
      if (_original != null || _android != null) return;
      final project = directory.parent;
      final retained = Directory('${project.path}/$nativeReplayFolder');
      AppleProgress? original;
      String? issue;
      try {
        original = await AppleProgress.open(
          Directory('${retained.path}/ios-progress'),
        );
        if (original?.count == 0) original = null;
      } on FormatException {
        issue = 'Earlier drawing progress could not be opened.';
      }
      if (original == null &&
          convertAndroid &&
          defaultTargetPlatform == TargetPlatform.iOS &&
          (await File('${retained.path}/process.tsr').exists() ||
              await File('${retained.path}/process-portable.tsr').exists())) {
        await const MethodChannel('dev.tipstroke/legacy-gallery')
            .invokeMethod<bool>('prepareAndroidReplay', project.path);
        original = await AppleProgress.open(
          Directory('${project.path}/android-replay-cache-v1'),
        );
      }
      if (original == null &&
          convertAndroid &&
          defaultTargetPlatform == TargetPlatform.android) {
        _android = await AndroidProgress.open(retained);
      }
      originalIssue =
          _android?.note ??
          (original == null && _android == null ? issue : null);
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
    _ids = inventory.ids;
    _unlimited = await _setting.exists();
    bytes = inventory.bytes;
    await reloadSettings();
    _width = inventory.width ?? _width;
    _height = inventory.height ?? _height;
    if (inventory.issue == null || stopped == inventory.issue) return false;
    stopped = inventory.issue;
    return true;
  }

  Future<void> _persistReason() async {
    final f = File('${directory.path}/stopped.txt');
    await f.writeAsString(stopped!, flush: true);
  }

  SketchDiskImage? _latest;
  bool _resumePending = false;

  void capture(Sketch doc) {
    if (stopped != null || paused) return;
    final image = doc.snapshotForDisk(currentFrameOnly: true);
    if (_latest != null) {
      _latest = image;
    } else {
      _queue(image);
    }
  }

  void _queue(SketchDiskImage image) {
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
    // Always allow one write. Under pressure keep just the latest pending
    // checkpoint, including when unlimited disk recording is enabled.
    if (_queued > 0 && _pendingBytes + addedBytes > queueBudget) {
      _latest = image;
      return;
    }
    for (final buffer in buffers) {
      _bufferOwners.update(buffer, (n) => n + 1, ifAbsent: () => 1);
    }
    _queued++;
    _pendingBytes += addedBytes;
    _tail = _tail
        .then((_) async {
          if (_encodeFailed || paused) return;
          try {
            await store.saveCaptured(image, (added) async {
              final id = _ids.isEmpty ? 0 : _ids.last + 1;
              final frame = _frame(id);
              final temp = await store.file.copy('${frame.path}.tmp');
              await temp.rename(frame.path);
              _width = image.width;
              _height = image.height;
              _ids.add(id);
              bytes += added;
              _updateWarning();
              if (_resumePending) {
                // A failed or interrupted write must remain eligible to retry.
                await File('${directory.path}/stopped.txt').delete();
                _resumePending = false;
                return false;
              }
              if (!_sample ||
                  _unlimited ||
                  _ids.length <= 2 ||
                  (bytes <= budget && _ids.length <= actionLimit))
                return false;
              final cut = await compute(compactProgress, (
                path: directory.path,
                ids: _ids,
                budget: budget,
                limit: actionLimit,
              ));
              _ids = cut.ids;
              bytes = cut.bytes;
              return true;
            });
          } catch (e) {
            _encodeFailed = true;
            stopped = e is FormatException
                ? e.message
                : 'Recording stopped because it could not be saved.';
            try {
              if (!_resumePending) await _persistReason();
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
          if (_queued == 0 && _latest != null) {
            final newest = _latest!;
            _latest = null;
            if (!_encodeFailed) _queue(newest);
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
    ).readVersion(doc, _frame(_ids[index - prefix]));
    return doc;
  }
}
