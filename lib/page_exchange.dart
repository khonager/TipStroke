import 'dart:convert';
import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show compute;

import 'artwork_export.dart';
import 'export_destination.dart';
import 'page_book.dart';
import 'canvas_package.dart';
import 'prototype_project.dart';
import 'native_package.dart'
    show nativePackageByteLimit, nativePackageEntryLimit;
import 'sketch.dart';
import 'sketch_store.dart';

typedef NamedBook = ({Directory directory, String title});

Future<void> _writeBooks(
  ({String path, List<NamedBook> books, String? drawings}) request,
) async {
  final zip = ZipFileEncoder()..create(request.path);
  try {
    final names = <String>[];
    final canvases = <String, Object>{};
    int bytes = 0, entries = 0;
    void account(int length) {
      bytes += length;
      if (++entries > nativePackageEntryLimit ||
          bytes > nativePackageByteLimit) {
        throw const FormatException(
          'Project exceeds the portable archive limit.',
        );
      }
    }

    for (final (index, item) in request.books.indexed) {
      names.add(item.title);
      final prefix = 'books/$index/';
      if (await PrototypeProject.views(item.directory).exists()) {
        final files = <String, int>{};
        await visitCanvasFiles(item.directory, (path, file) async {
          if (files.containsKey(path) ||
              await FileSystemEntity.type(file.path, followLinks: false) !=
                  FileSystemEntityType.file) {
            throw const FormatException('Invalid canvas file.');
          }
          final length = await file.length();
          account(length);
          files[path] = length;
          await zip.addFile(file, '$prefix$path', ZipFileEncoder.store);
        });
        canvases['$index'] = {'renderer': 'pixel', 'files': files};
        continue;
      }
      final book = await PageBook.open(item.directory);
      Future<void> add(File file) async {
        final relative = file.path.substring(item.directory.path.length + 1);
        account(await file.length());
        await zip.addFile(file, '$prefix$relative', ZipFileEncoder.store);
      }

      await for (final entry in book.activeEntries) {
        if (entry is File) await add(entry);
        if (entry is Directory) {
          await for (final file in entry.list(
            recursive: true,
            followLinks: false,
          )) {
            if (file is File) await add(file);
          }
        }
      }
    }
    if (request.drawings case final path?) {
      account(await File(path).length());
      await zip.addFile(File(path), 'drawings.tipstroke', ZipFileEncoder.store);
    }
    final header = ArchiveFile.string(
      'tipstroke.json',
      jsonEncode({
        'format': 'TipStroke',
        'version': canvases.isEmpty ? 2 : 3,
        if (canvases.isNotEmpty) 'canvases': canvases,
        'books': names,
        'includesDrawings': request.drawings != null,
      }),
    );
    if (header.size > 8 * 1024 * 1024)
      throw const FormatException('Project index too large.');
    account(header.size);
    zip.addArchiveFile(header);
  } finally {
    await zip.close();
  }
}

Future<void> writePageArchive(
  File output,
  List<NamedBook> books, {
  File? drawings,
}) => compute(_writeBooks, (
  path: output.path,
  books: books,
  drawings: drawings?.path,
));

Future<bool> sharePageBook(
  BuildContext context,
  PageBook book,
  String title,
) async {
  final destination = await chooseExportDestination(
    context,
    'application/octet-stream',
  );
  if (destination == null || !context.mounted) return false;
  return deliverPageBooks(context, destination, [
    (directory: book.directory, title: title),
  ]);
}

Future<bool> deliverPageBooks(
  BuildContext context,
  ExportDestination destination,
  List<NamedBook> books, {
  File? drawings,
}) async {
  final tmp = await Directory.systemTemp.createTemp('tipstroke-pages-');
  try {
    final title = books.length == 1 && drawings == null
        ? books.first.title.replaceAll(RegExp(r'[^\w .-]'), '_')
        : 'Drawings';
    final file = File('${tmp.path}/$title.tipstroke');
    await writePageArchive(file, books, drawings: drawings);
    if (!context.mounted) return false;
    return await deliverExportFile(
      context,
      destination,
      file,
      '$title.tipstroke',
      'application/octet-stream',
    );
  } finally {
    await tmp.delete(recursive: true);
  }
}

Future<void> writePageSequence(
  File output,
  PageBook book,
  void Function(int) progress,
) async {
  final tmp = await Directory.systemTemp.createTemp('tipstroke-page-png-');
  final zip = ZipFileEncoder()..create(output.path);
  try {
    for (var i = 0; i < book.count; i++) {
      progress(i);
      final doc = Sketch(), file = book.artwork(await book.idAt(i));
      doc.videoDirectory = file.parent;
      if (!await file.exists() &&
          !await File('${file.path}.previous').exists()) {
        throw FormatException('Missing artwork on page ${i + 1}.');
      }
      await SketchStore(file).readArtwork(doc);
      book.resolveColors(doc);
      final png = File('${tmp.path}/page.png');
      await png.writeAsBytes(
        await encodeCurrentArtwork(
          doc,
          ArtworkFormat.png,
          divisor: 1,
          includePaper: true,
        ),
      );
      await zip.addFile(
        png,
        'page-${(i + 1).toString().padLeft(book.count.toString().length, '0')}.png',
        ZipFileEncoder.store,
      );
    }
  } finally {
    await zip.close();
    await tmp.delete(recursive: true);
  }
}
