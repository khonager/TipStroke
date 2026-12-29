import 'dart:io';
import 'package:flutter/foundation.dart' show compute;

/// Native replay files stay in their original format during project exchange.
const nativeReplayFolder = 'native-replay';

Future<bool> hasNativeReplay(Directory root) async {
  for (final name in [
    'process.tsr',
    'process-portable.tsr',
    'ios-progress/index.json',
    'ios-progress/import-note.txt',
  ]) {
    if (await FileSystemEntity.type('${root.path}/$name', followLinks: false) ==
        FileSystemEntityType.file)
      return true;
  }
  return false;
}

Future<Directory> retainNativeReplay(
  Directory source,
  Directory project,
) async {
  final destination = Directory('${project.path}/$nativeReplayFolder');
  if (await destination.exists()) return destination;
  await compute(_copyNativeReplay, (
    source: source.path,
    destination: destination.path,
  ));
  return destination;
}

void _copyNativeReplay(({String source, String destination}) paths) {
  final destination = Directory(paths.destination);
  destination.parent.createSync(recursive: true);
  final staging = destination.parent.createTempSync('.copying-replay-');
  try {
    for (final entry in nativeReplayFiles(Directory(paths.source))) {
      final target = File('${staging.path}/${entry.name}');
      target.parent.createSync(recursive: true);
      entry.file.copySync(target.path);
    }
    try {
      staging.renameSync(destination.path);
    } on FileSystemException {
      if (!destination.existsSync()) rethrow;
    }
  } finally {
    if (staging.existsSync()) staging.deleteSync(recursive: true);
  }
}

Iterable<({String name, File file})> nativeReplayFiles(Directory root) sync* {
  if (!root.existsSync()) return;
  for (final name in ['process.tsr', 'process-portable.tsr']) {
    final path = '${root.path}/$name';
    if (FileSystemEntity.typeSync(path, followLinks: false) ==
        FileSystemEntityType.file) {
      yield (name: name, file: File(path));
    }
  }
  final folder = Directory('${root.path}/ios-progress');
  if (FileSystemEntity.typeSync(folder.path, followLinks: false) !=
      FileSystemEntityType.directory)
    return;
  for (final entry in folder.listSync(followLinks: false)) {
    if (entry is! File) continue;
    final name = entry.uri.pathSegments.last;
    if (name == 'index.json' ||
        name == 'import-note.txt' ||
        name == 'android-prefix.json' ||
        RegExp(r'^\d{5}\.action$').hasMatch(name)) {
      yield (name: 'ios-progress/$name', file: entry);
    }
  }
}
