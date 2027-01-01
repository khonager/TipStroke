import 'dart:convert';
import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show compute;

import 'gallery_order.dart';
import 'native_import.dart';
import 'native_package.dart'
    show nativePackageByteLimit, nativePackageEntryLimit;
import 'sketch.dart';

Future<List<String>> _unpack(({String file, String dest}) request) async {
  final input = InputFileStream(request.file);
  try {
    final names = <String>{};
    final lengths = <String, int>{};
    var entries = 0;
    final archive = ZipDecoder().decodeStream(
      input,
      verify: true,
      callback: (entry) {
        if (++entries > nativePackageEntryLimit) {
          throw const FormatException('Too many project files.');
        }
        // Archive keeps only the last entry with a given name.
        if (entry.isFile && !names.add(entry.name)) {
          throw const FormatException('Duplicate project file.');
        }
      },
    );
    var total = 0;
    for (final entry in archive) {
      if (entry.isSymbolicLink)
        throw const FormatException('Invalid project file.');
      if (!entry.isFile) continue;
      final parts = entry.name.split('/');
      if (parts.any(
        (p) =>
            p.isEmpty ||
            p == '.' ||
            p == '..' ||
            p.contains('\\') ||
            p.contains('\u0000'),
      ))
        throw const FormatException('Invalid project file path.');
      lengths[entry.name] = entry.size;
      total += entry.size;
      if (entry.size < 0 || total > nativePackageByteLimit)
        throw const FormatException(
          'Project package exceeds the native 2 GiB limit.',
        );
      final file = File('${request.dest}/${entry.name}');
      await file.parent.create(recursive: true);
      final out = OutputFileStream(file.path);
      try {
        entry.writeContent(out);
      } on ArchiveChecksumException {
        throw FormatException('Damaged project file: ${entry.name}');
      } finally {
        await out.close();
      }
      if (await file.length() != entry.size)
        throw const FormatException('Incomplete project file.');
    }
    final header = File('${request.dest}/tipstroke.json');
    if (!await header.exists() || await header.length() > 8 * 1024 * 1024)
      throw const FormatException('Invalid TipStroke package.');
    final meta = jsonDecode(await header.readAsString());
    if (meta is Map &&
        meta['format'] == 'TipStroke' &&
        (meta['version'] == 2 || meta['version'] == 3) &&
        meta['books'] is List &&
        (meta['books'] as List).isNotEmpty &&
        (meta['books'] as List).every(
          (name) =>
              name is String && name.trim().isNotEmpty && name.length <= 120,
        ) &&
        meta['includesDrawings'] is bool) {
      if (meta['version'] == 3) {
        final canvases = meta['canvases'];
        if (canvases is! Map || canvases.isEmpty)
          throw const FormatException('Missing canvas index.');
        final pending = Set.of(canvases.keys);
        for (int i = 0; i < (meta['books'] as List).length; i++) {
          if (!pending.remove('$i')) continue;
          final spec = canvases['$i'];
          if (spec is! Map ||
              spec['renderer'] != 'pixel' ||
              spec['files'] is! Map)
            throw const FormatException('Unsupported canvas renderer.');
          final files = spec['files'] as Map;
          if (!files.containsKey('sketch.bin') ||
              !files.containsKey('canvas-views-v1/prototype.json') ||
              !files.containsKey('canvas-views-v1/comic-index.json'))
            throw const FormatException('Incomplete canvas.');
          for (final e in files.entries) {
            if (e.value is! int ||
                lengths.remove('books/$i/${e.key}') != e.value)
              throw const FormatException('Incomplete canvas file.');
          }
        }
        if (pending.isNotEmpty ||
            lengths.keys.any(
              (path) =>
                  path.startsWith('books/') &&
                  canvases.containsKey(path.split('/')[1]),
            ))
          throw const FormatException('Invalid canvas inventory.');
      } else if (meta.containsKey('canvases')) {
        throw const FormatException('Unsupported canvas package.');
      }
      return [];
    }
    if (meta is! Map ||
        meta['format'] != 'TipStroke' ||
        meta['version'] != 1 ||
        meta['drawings'] is! List)
      throw const FormatException('Unsupported TipStroke package.');
    final ids = <String>{};
    for (final id in meta['drawings'] as List) {
      if (id is! String ||
          !RegExp(r'^[a-zA-Z0-9_-]+$').hasMatch(id) ||
          !ids.add(id))
        throw const FormatException('Invalid drawing ID.');
    }
    if (ids.isEmpty || ids.length > 10000)
      throw const FormatException('Invalid drawing count.');
    return ids.toList();
  } finally {
    await input.close();
  }
}

Future<T> _withPackage<T>(
  File file,
  Future<T> Function(Directory directory, List<String> ids) use,
) async {
  final tmp = await Directory.systemTemp.createTemp('tipstroke-package');
  try {
    final ids = await compute(_unpack, (file: file.path, dest: tmp.path));
    return await use(tmp, ids);
  } finally {
    await tmp.delete(recursive: true);
  }
}

Future<List<({String name, Sketch sketch})>> openNativePackage(
  File file, {
  Future<void> Function(List<({String name, Sketch sketch})>)? persist,
}) => _withPackage(file, (directory, ids) async {
  if (ids.isEmpty)
    throw const FormatException(
      'Open multi-page projects with the gallery importer.',
    );
  final drawings = [
    for (final id in ids)
      await importNativeDrawing(Directory('${directory.path}/drawings/$id')),
  ];
  if (persist != null) {
    await persist(drawings);
  } else if (drawings.any(
    (d) =>
        d.sketch.pendingVideoSources.isNotEmpty ||
        d.sketch.nativeReplayDirectory != null ||
        d.sketch.progressDirectory != null,
  )) {
    throw const FormatException(
      'Use the gallery importer to keep media and drawing progress with a project.',
    );
  }
  return drawings;
});

typedef NativeDrawingVisitor = Future<void> Function(
  GallerySourceDrawing item,
  String name,
  Sketch sketch,
  String? stackName,
);

/// Read and persist each drawing in turn so a whole album needn't fit in RAM.
Future<void> visitNativePackage(
  File file,
  NativeDrawingVisitor visit, {
  void Function(DateTime?)? onModified,
  Future<void> Function(Directory, String)? visitCanvas,
  Future<void> Function(Directory, String)? visitBook,
}) => _withPackage(file, (directory, ids) async {
  if (ids.isEmpty) {
    if (visitBook == null)
      throw const FormatException(
        'Multi-page import requires a book destination.',
      );
    final header = jsonDecode(
      await File('${directory.path}/tipstroke.json').readAsString(),
    );
    if (header['version'] == 3 && visitCanvas == null)
      throw const FormatException('Canvas import requires a current gallery.');
    if (header['includesDrawings'] == true) {
      await visitNativePackage(
        File('${directory.path}/drawings.tipstroke'),
        visit,
        onModified: onModified,
      );
    }
    for (final (index, name)
        in (header['books'] as List).cast<String>().indexed) {
      final receive = header['canvases']?['$index'] != null
          ? visitCanvas!
          : visitBook;
      await receive(Directory('${directory.path}/books/$index'), name);
    }
    return;
  }
  final layout = readGalleryOrder({
    for (final id in ids) id: id,
  }, await readGalleryOrderFile(File('${directory.path}/gallery.json')));
  for (final item in layout.drawings) {
    final drawing = await importNativeDrawing(
      Directory('${directory.path}/drawings/${item.id}'),
      onModified: onModified,
    );
    await visit(
      item,
      drawing.name,
      drawing.sketch,
      layout.stacks[item.stackId],
    );
  }
});

Future<void> chooseNativePackage(
  NativeDrawingVisitor visit, {
  File? incoming,
  bool temporary = true,
  void Function(DateTime?)? onModified,
  Future<void> Function(Directory, String)? visitCanvas,
  Future<void> Function(Directory, String)? visitBook,
}) async {
  if (incoming != null) {
    try {
      await visitNativePackage(
        incoming,
        visit,
        visitCanvas: visitCanvas,
        visitBook: visitBook,
        onModified: onModified,
      );
    } finally {
      if (temporary) await incoming.delete();
    }
    return;
  }
  final picked = await FilePicker.pickFile(
    dialogTitle: 'Import TipStroke project',
  );
  if (picked == null) return;
  final temp = await Directory.systemTemp.createTemp('tipstroke-picked');
  try {
    final file = File('${temp.path}/drawing.tipstroke');
    await picked.readAsByteStream().cast<List<int>>().pipe(file.openWrite());
    await visitNativePackage(
      file,
      visit,
      visitCanvas: visitCanvas,
      visitBook: visitBook,
      onModified: onModified,
    );
  } finally {
    await temp.delete(recursive: true);
  }
}
