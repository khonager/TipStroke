import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show compute;

import 'sketch_store.dart';
import 'progress_archive.dart';

const packagedProgressFolder = 'flutter-progress-v1';

/// Completed step manifests and the blobs they reference are immutable.
Iterable<({String name, File file})> progressPackageFiles(Directory dir) sync* {
  if (!dir.existsSync()) return;
  final files = <int>{};
  for (final f in dir.listSync(followLinks: false).whereType<File>()) {
    final name = f.uri.pathSegments.last;
    final match = progressFramePattern.firstMatch(name);
    if (match == null) continue;
    final id = int.parse(match[1]!);
    if (name != progressFrameName(id))
      throw const FormatException('Invalid step name.');
    files.add(id);
  }
  final frames = progressFrames(dir, files);
  if (frames.missing)
    throw const FormatException('Missing drawing progress step.');
  final blobs = <String>{};
  for (var i = 0; i < frames.ids.length; i++) {
    final frame = File('${dir.path}/${progressFrameName(frames.ids[i])}');
    // Packages retain the original contiguous format for older readers.
    final name = progressFrameName(i);
    if (frame.lengthSync() > 32 * 1024 * 1024) {
      throw const FormatException('Invalid drawing progress step.');
    }
    final manifest = jsonDecode(frame.readAsStringSync());
    if (manifest is! Map<String, dynamic> ||
        manifest['format'] != 'tipstroke.tiles' ||
        manifest['version'] != 1 ||
        manifest['revision'] is! String) {
      throw const FormatException('Invalid drawing progress manifest.');
    }
    for (final blob in SketchStore.manifestReferences(manifest)) {
      if (!blobs.add(blob)) continue;
      final path = 'current.tiles/$blob';
      final file = File('${dir.path}/$path');
      if (FileSystemEntity.typeSync(file.path, followLinks: false) !=
          FileSystemEntityType.file) {
        throw const FormatException('Missing drawing progress pixels.');
      }
      yield (name: path, file: file);
    }
    yield (name: name, file: frame);
  }
  final stopped = File('${dir.path}/stopped.txt');
  if (stopped.existsSync() && stopped.lengthSync() <= 4096) {
    yield (name: 'stopped.txt', file: stopped);
  }
}

Future<void> installPackagedProgress(Directory source, Directory project) =>
    compute(_install, (source: source.path, project: project.path));

void _install(({String source, String project}) paths) {
  final project = Directory(paths.project)..createSync(recursive: true);
  final dir = project.createTempSync('.importing-progress-');
  try {
    File? last;
    for (final entry in progressPackageFiles(Directory(paths.source))) {
      final target = File('${dir.path}/${entry.name}');
      target.parent.createSync(recursive: true);
      entry.file.copySync(target.path);
      if (entry.name.startsWith('frame-')) last = target;
    }
    last?.copySync('${dir.path}/current');
    dir.renameSync('${project.path}/sketch.bin.progress');
  } finally {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  }
}
