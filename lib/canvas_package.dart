import 'dart:io';

import 'native_replay_files.dart';
import 'page_book.dart';
import 'progress_package.dart';
import 'prototype_project.dart';
import 'sketch.dart';
import 'sketch_store.dart';

/// Traverse only published artwork. Do not package backups, retired pages,
/// scratch files, local brushes or caches.
Future<void> visitCanvasFiles(
  Directory root,
  Future<void> Function(String, File) emit,
) async {
  final views = PrototypeProject.views(root);
  final board = await PrototypeProject.open(views, canvas: true);
  final book = await PageBook.open(views, shared: true);
  final ids = board.pages.map((p) => p.id).toSet();
  if (book.width != board.width ||
      book.height != board.height ||
      book.count != ids.length ||
      book.currentId != await book.idAt(book.selected))
    throw const FormatException('Canvas and reading order disagree.');
  for (int i = 0; i < book.count; i++) {
    if (!ids.remove(await book.idAt(i)))
      throw const FormatException('Unknown or duplicate page.');
  }
  for (final name in [
    'prototype.json',
    'comic-index.json',
    for (final f in book.publishedOrder) 'order/${f.uri.pathSegments.last}',
  ]) {
    await emit('canvas-views-v1/$name', File('${views.path}/$name'));
  }
  for (final p in board.pages) {
    for (final alt in [false, if (board.hasAlternate(p.id)) true]) {
      final file = board.artwork(p.id, alternate: alt);
      final folder = file.parent;
      final base = folder.path == root.path
          ? ''
          : 'canvas-views-v1/projects/${folder.uri.pathSegments.lastWhere((s) => s.isNotEmpty)}/';
      final doc = Sketch();
      final tiles = await SketchStore(file).readPublishedPage(doc);
      if (doc.width != (alt ? board.height : board.width) ||
          doc.height != (alt ? board.width : board.height))
        throw const FormatException('Wrong page dimensions.');
      book.resolveColors(doc);
      await emit('${base}sketch.bin', file);
      for (final blob in tiles) {
        await emit(
          '${base}sketch.bin.tiles/$blob',
          File('${file.path}.tiles/$blob'),
        );
      }
      // Read referenced sources without taking a second snapshot of the paint.
      final media = <String>{
        if (doc.videoEdit case final video?)
          for (final asset in video.assets.values) asset.fileName,
        for (final sound in doc.sounds) sound.asset.fileName,
      };
      for (final name in media) {
        final source = File('${folder.path}/media/$name');
        if (await source.length() == 0)
          throw const FormatException('Empty media asset.');
        await emit('${base}media/$name', source);
      }
      for (final e in nativeReplayFiles(
        Directory('${folder.path}/$nativeReplayFolder'),
      )) {
        await emit('$base$nativeReplayFolder/${e.name}', e.file);
      }
      for (final e in progressPackageFiles(
        Directory('${file.path}.progress'),
      )) {
        await emit('${base}sketch.bin.progress/${e.name}', e.file);
      }
    }
  }
}

/// Only called inside GalleryStore.create's unpublished staging directory.
Future<void> restoreCanvas(Directory source, Directory destination) async {
  await visitCanvasFiles(source, (path, file) async {
    final target = File('${destination.path}/$path');
    await target.parent.create(recursive: true);
    await file.copy(target.path);
  });
  final board = await PrototypeProject.open(
    PrototypeProject.views(destination),
    canvas: true,
  );
  for (final p in board.pages) {
    for (final alt in [false, if (board.hasAlternate(p.id)) true]) {
      final folder = board.artwork(p.id, alternate: alt).parent;
      if (folder.path != destination.path)
        await File('${folder.path}/name.txt')
            .writeAsString(p.title, flush: true);
    }
  }
}
