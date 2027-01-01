import 'dart:convert';
import 'dart:io';

import 'gallery_sort.dart';
import 'gallery_store.dart';
import 'hybrid_projects.dart';
import 'ink_mode.dart';
import 'page_book.dart';
import 'prototype_project.dart';

/// A gallery reference, never a single-sketch package. IDs used in the
/// organization file are namespaced, while disk IDs and child IDs stay native.
class LinkedProject extends GalleryProject implements CategorizedProject {
  LinkedProject.prototype(PrototypeSummary item)
    : board = item, hybrid = null,
      super(item.directory, item.title, item.modified, aspectRatio: item.ratio);
  LinkedProject.canvas(HybridProject item)
    : board = null, hybrid = item,
      super(item.canvas.parent, item.title, item.modified, aspectRatio: item.aspectRatio);

  final PrototypeSummary? board;
  final HybridProject? hybrid;
  String get _key => board?.id ?? hybrid!.id;
  String get _folder => board == null ? 'hybrid-v1' : 'prototypes';
  @override
  String get id => board != null ? 'gallery-prototype:$_key' : 'gallery-hybrid:$_key';
  @override
  GalleryCategory get category => board == null
      ? GalleryCategory.hybrid : GalleryCategory.prototype;
  String get subtitle => board?.pageCount ??
      (hybrid!.adaptive ? 'Adaptive Hybrid' : 'Hybrid');

  static Future<List<LinkedProject>> catalog(Directory root) async => [
    for (final item in await PrototypeProject.catalog(Directory('${root.path}/prototypes')))
      LinkedProject.prototype(item),
    if (showInkExperiments)
      for (final item in await HybridProjects(root).list())
        LinkedProject.canvas(item),
  ];

  static Future<void> _checkDirectory(Directory dir) async {
    if (await FileSystemEntity.type(dir.path, followLinks: false) != FileSystemEntityType.directory) {
      throw const FileSystemException('Project folder is unavailable.');
    }
  }

  Future<void> _check(Directory root) async {
    if (directory.path != '${root.path}/$_folder/$_key') {
      throw const FormatException('Project has moved.');
    }
    await _checkDirectory(root);
    await _checkDirectory(directory.parent);
    await _checkDirectory(directory);
    if (board != null) {
      await PrototypeProject.open(directory);
    } else {
      await HybridProjects(root).open(_key);
    }
  }

  /// Publish only a complete sibling. Keep every page, link, alternate layout,
  /// pigment checkpoint and undo record, including unknown metadata fields.
  Future<String> duplicateIn(Directory root) async {
    await _check(root);
    final pending = await directory.parent.createTemp('.copy-');
    final prefix = hybrid == null ? '' : hybrid!.adaptive ? 'ah-' : 'h-';
    final key = '$prefix${PageBook.newId()}';
    try {
      await _copyTree(directory, pending, root: true);
      final file = File('${pending.path}/${board == null ? 'project' : 'prototype'}.json');
      final header = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      if (hybrid != null) header['id'] = key;
      final title = StringBuffer();
      for (final rune in name.runes) {
        if (title.length + (rune > 65535 ? 2 : 1) > 115) break;
        title.writeCharCode(rune);
      }
      header['title'] = '$title copy';
      final bytes = utf8.encode(jsonEncode(header));
      if (hybrid != null && bytes.length > 8192) {
        throw const FormatException('The copy metadata is too large.');
      }
      await file.writeAsBytes(bytes, flush: true);
      if (board != null) await PrototypeProject.open(pending);
      final dest = '${directory.parent.path}/$key';
      await _requireAbsent(dest);
      await pending.rename(dest);
      return board != null ? 'gallery-prototype:$key' : 'gallery-hybrid:$key';
    } finally {
      if (await pending.exists()) await pending.delete(recursive: true);
    }
  }

  static Future<void> _copyTree(Directory from, Directory to, {bool root = false}) async {
    await for (final entry in from.list(followLinks: false)) {
      final name = entry.uri.pathSegments.lastWhere((s) => s.isNotEmpty);
      if (root && name == 'opened') continue;
      final path = '${to.path}/$name';
      if (entry is File) {
        await entry.copy(path);
      } else if (entry is Directory) {
        await _copyTree(entry, await Directory(path).create());
      } else {
        throw const FileSystemException('Cannot copy a linked file.');
      }
    }
  }

  static Future<void> _requireAbsent(String path) async {
    if (await FileSystemEntity.type(path, followLinks: false) != FileSystemEntityType.notFound) {
      throw const FormatException('A project with this ID already exists.');
    }
  }

  /// Rename the entire native directory on the same volume. A namespaced
  /// trash root keeps ordinary sketch readers away from unrelated formats.
  Future<void> moveIn(GalleryStore store, {required bool toTrash}) async {
    final from = toTrash ? store.root : store.linkedTrash;
    final to = toTrash ? store.linkedTrash : store.root;
    await _check(from);
    await to.create();
    await _checkDirectory(to);
    final folder = await Directory('${to.path}/$_folder').create();
    await _checkDirectory(folder);
    final dest = '${folder.path}/$_key';
    await _requireAbsent(dest);
    if (toTrash) await store.markLinkedTrash(directory);
    final moved = await directory.rename(dest);
    if (!toTrash) await store.clearLinkedStamp(moved);
  }
}
