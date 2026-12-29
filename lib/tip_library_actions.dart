import 'dart:io' show File;
import 'dart:convert';
import 'dart:typed_data';

import 'imported_sources.dart';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/material.dart';

import 'package:flutter/services.dart' show rootBundle;

import 'brush_catalog.dart';
import 'brush_library_panel.dart';
import 'color_tools.dart';
import 'brush_exchange.dart';
import 'procreate_import.dart';
import 'procreate_archive.dart' show maxSourceLibraryBytes, validateSourceIndex;
import 'brush_preferences.dart';
import 'brush_comparison_dialog.dart';
import 'brush_performance.dart';
import 'brush_performance_run.dart';
import 'brush_performance_dialog.dart';
import 'export_destination.dart';
import 'tip_group_picker.dart';
import 'tip_icon.dart';

/// Library management lives in the expanded picker.
mixin TipLibraryActions<T extends StatefulWidget> on State<T> {
  BrushPreferences get shelf;
  String? error;
  bool busy = false;
  bool favoritesFull(LibraryBrush brush) =>
      shelf.favorites.length >= 200 && !shelf.favorites.contains(brush.id);
  Future<LibraryBrush?> editInStudio(
    LibraryBrush base, {
    required bool duplicate,
    bool blank = false,
    String? destination,
    required int color,
    ArtistColors? artistColors,
    ValueChanged<int>? onInkSelected,
  }) async {
    final copyName = base.name.length > 55
        ? base.name.substring(0, 55)
        : base.name;
    final brush = duplicate
        ? LibraryBrush.fromPackage({
            ...base.package(),
            'name': blank ? 'New tip' : '$copyName copy',
          })
        : base;
    final accepted = await tuneLibraryBrush(
      context,
      brush,
      shelf.finger,
      (value) => shelf.finger = value,
      () {},
      editMetadata: true,
      artistColors: artistColors,
      onInkSelected: onInkSelected,
      color: color,
      library: duplicate ? null : shelf,
      templates: duplicate ? shelf : null,
      canReplaceDefault: !duplicate && shelf.ownsDefault(brush),
    );
    if (!accepted || !mounted) return null;
    if (duplicate) {
      final current = shelf.create(brush.name, brush);
      if (destination case final category?
          when shelf.categories[category]!.length < maxBrushPackMembers)
        shelf.categories[category]!.add(current.id);
      return current;
    }
    return brush;
  }

  File get sourceZip =>
      File('${shelf.file.parent.path}/local-source-library.zip');

  Future<(File, String)?> pickSources() async {
    final images = await FilePicker.pickFile(type: FileType.any);
    if (!mounted || images == null) return null;
    const tooLarge = FormatException(
      'Source ZIP exceeds 256 MiB. Choose a smaller selection.',
    );
    if ((await images.length() ?? 0) > maxSourceLibraryBytes) throw tooLarge;
    await shelf.file.parent.create(recursive: true);
    final temp = await shelf.file.parent.createTemp('source-stage-');
    try {
      final zip = File('${temp.path}/images.zip');
      var count = 0;
      final sink = zip.openWrite();
      try {
        await sink.addStream(
          images.readAsByteStream().map((part) {
            count += part.length;
            if (count > maxSourceLibraryBytes) throw tooLarge;
            return part;
          }),
        );
      } finally {
        await sink.close();
      }
      await compute(validateSourceIndex, zip);
      return (zip, images.name);
    } catch (_) {
      await temp.delete(recursive: true);
      rethrow;
    }
  }

  Future<void> manageSources() async {
    final zip = sourceZip;
    final present = await zip.exists();
    final mb = present ? (await zip.length() / 1048576).toStringAsFixed(1) : '';
    if (!mounted) return;
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: const Text('Local source library'),
        content: Text(
          '${present ? "Installed · $mb MiB" : "No ZIP installed"}\n\nUse your own PNG or JPEG sources for missing Procreate references on this device. Embedded images take priority. Removing or replacing this ZIP leaves existing tips intact.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
          if (present)
            TextButton(
              onPressed: () => Navigator.pop(ctx, 'remove'),
              child: const Text('Remove ZIP'),
            ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, 'pick'),
            child: Text(present ? 'Replace ZIP' : 'Install ZIP'),
          ),
        ],
      ),
    );
    if (!mounted || result == null) return;
    if (result == 'remove') {
      await zip.delete();
    } else {
      final staged = await pickSources();
      if (staged == null) return;
      try {
        await staged.$1.rename(zip.path);
      } finally {
        await staged.$1.parent.delete(recursive: true);
      }
    }
    if (mounted)
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(
          content: Text(
            result == 'remove'
                ? 'Source library removed'
                : 'Source library installed',
          ),
        ),
      );
  }

  Future<BrushPack?> pickPack() async {
    final file = await FilePicker.pickFile(type: FileType.any);
    if (file == null) return null;
    if ((await file.length() ?? 0) > maxBrushFileBytes)
      throw const FormatException('Tip pack exceeds 32 MB.');
    final buffer = BytesBuilder(copy: false);
    await for (final part in file.readAsByteStream()) {
      if (buffer.length + part.length > maxBrushFileBytes)
        throw const FormatException('Tip pack exceeds 32 MB.');
      buffer.add(part);
    }
    if (RegExp(
      r'\.(brush(set)?|zip)$',
      caseSensitive: false,
    ).hasMatch(file.name)) {
      final original = buffer.takeBytes();
      final installed = sourceZip;
      final local = await installed.exists();
      String? notice;
      BrushConversion result;
      if (local) {
        try {
          result = await convertProcreate(
            file.name,
            original,
            sourceFile: installed,
          );
          notice = 'Local source library enabled';
        } catch (e) {
          result = await convertProcreate(file.name, original);
          if (result.canSupply) notice = 'Local library unused · $e';
        }
      } else {
        result = await convertProcreate(file.name, original);
      }
      (File, String)? staged;
      var remember = false;
      try {
        while (mounted) {
          final decision = await showDialog<String>(
            context: context,
            builder: (ctx) => StatefulBuilder(
              builder: (ctx, refresh) => AlertDialog(
                scrollable: true,
                constraints: const BoxConstraints(maxWidth: 560),
                title: const Text('Import from Procreate?'),
                content: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      [
                        if (staged != null)
                          'Source ZIP · ${staged.$2}'
                        else if (notice != null)
                          notice,
                        result.report,
                      ].join('\n\n'),
                    ),
                    if (staged != null)
                      CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          local
                              ? 'Replace local source library'
                              : 'Remember ZIP on this device',
                        ),
                        value: remember,
                        onChanged: (v) => refresh(() => remember = v == true),
                      ),
                  ],
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('Cancel'),
                  ),
                  if (staged == null && result.canSupply)
                    TextButton(
                      onPressed: () => Navigator.pop(ctx, 'sources'),
                      child: const Text('Add source ZIP'),
                    ),
                  FilledButton(
                    onPressed: () => Navigator.pop(ctx, 'import'),
                    child: const Text('Import'),
                  ),
                ],
              ),
            ),
          );
          if (!mounted || decision == null) return null;
          if (decision == 'import') {
            if (remember && staged != null)
              await staged.$1.rename(installed.path);
            return result.pack;
          }
          staged = await pickSources();
          if (staged != null) {
            result = await convertProcreate(
              file.name,
              original,
              sourceFile: staged.$1,
            );
          }
        }
        return null;
      } finally {
        if (staged != null) await staged.$1.parent.delete(recursive: true);
      }
    }
    final pack = await compute(decodeBrushFile, buffer.takeBytes());
    return mounted ? pack : null;
  }

  Future<void> export(
    List<LibraryBrush> list, {
    String? label,
    bool share = false,
  }) async {
    final base = (label ?? list.single.name).replaceAll(
      RegExp(r'[/\\\x00-\x1f]'),
      '_',
    );
    await deliverExport(
      context,
      share ? ExportDestination.share : ExportDestination.files,
      '$base.${label == null ? 'tipbrush' : 'tipbrushpack'}',
      encodeBrushFile(list, group: label),
      'application/json',
    );
  }

  Future<void> testDefaults() async {
    final defaults = await shelf.factoryShelf();
    if (!mounted) return;
    await showBrushPerformance(context, [
      for (final b in defaults.brushes) BrushProbe.library(b),
    ], scope: 'Factory defaults');
  }

  Future<void> testBrush(LibraryBrush brush) =>
      showBrushPerformance(context, [BrushProbe.library(brush)]);
}

class TipLibraryMenu extends StatefulWidget {
  const TipLibraryMenu({
    super.key,
    required this.library,
    required this.tip,
    required this.row,
    required this.changed,
    required this.organize,
    required this.erasing,
    required this.color,
    required this.artistColors,
    required this.onInkSelected,
    required this.onSaved,
    this.onImported,
  });

  final BrushPreferences library;
  final LibraryBrush tip;
  final int color;
  final ArtistColors artistColors;
  final ValueChanged<int>? onInkSelected;
  final ValueChanged<LibraryBrush> onSaved;
  final ValueChanged<String>? onImported;
  final String row;
  final VoidCallback changed;
  final ValueChanged<TipLibraryEdit> organize;
  final bool erasing;

  @override
  State<TipLibraryMenu> createState() => _TipLibraryMenuState();
}

class _TipLibraryMenuState extends State<TipLibraryMenu>
    with TipLibraryActions<TipLibraryMenu> {
  @override
  BrushPreferences get shelf => widget.library;
  Future<void> action(Future<void> Function() run) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await run();
      await shelf.save();
    } catch (e) {
      error = e.toString();
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> choose(String key) async {
    final tip = widget.tip;
    final row = widget.row;
    error = null;
    var refresh = false;
    try {
      switch (key) {
        case 'create':
          final source = await rootBundle.loadString(
            'assets/brushes/new_tip_templates.json',
          );
          if (!mounted) return;
          final base = LibraryBrush.parse(source)
              .singleWhere((b) => b.style == TipStyle.ink);
          final next = await editInStudio(
            base,
            duplicate: true,
            blank: true,
            destination: row.isEmpty ? null : row,
            color: widget.color,
            artistColors: widget.artistColors,
            onInkSelected: widget.onInkSelected,
          );
          if (mounted && next != null) widget.onSaved(next);
        case 'hide':
          await action(() async => shelf.setHidden(tip, true));
          refresh = true;
        case 'restore':
          widget.organize(TipLibraryEdit.restore);
        case 'delete':
          final confirmed = await showDialog<bool>(
            context: context,
            builder: (ctx) => AlertDialog(
              title: Text('Delete ${tip.name}?'),
              content: const Text(
                'Existing drawings keep their painted strokes.',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: const Text('Delete'),
                ),
              ],
            ),
          );
          if (confirmed != true || !mounted) return;
          await action(() async {
            shelf.deleteCustom(tip.id);
          });
          refresh = true;
        case 'compare':
          await showBrushComparison(context, shelf, tip, row);
        case 'visible':
          await showBrushPerformance(context, [
            for (final b in shelf.brushesIn(null)) BrushProbe.library(b),
          ], scope: 'Visible tips');
        case 'bulk':
          widget.organize(TipLibraryEdit.deleteTips);
        case 'groups':
          widget.organize(TipLibraryEdit.groups);
        case 'membership':
          widget.organize(TipLibraryEdit.membership);
        case 'edit':
        case 'duplicate':
          final edited = await editInStudio(
            tip,
            duplicate: key == 'duplicate',
            destination: row.isEmpty ? null : row,
            color: widget.color,
            artistColors: widget.artistColors,
            onInkSelected: widget.onInkSelected,
          );
          if (edited == null || !mounted) return;
          widget.onSaved(edited);
        case 'import':
          final pack = await pickPack();
          if (pack == null || !mounted) return;
          String? installedGroup;
          await action(() async {
            installedGroup = shelf.installCollection(pack);
          });
          refresh = true;
          if (mounted && error == null) {
            if (installedGroup != null && widget.onImported != null) {
              widget.onImported!(installedGroup!);
              refresh = false;
            }
            ScaffoldMessenger.maybeOf(context)?.showSnackBar(
              SnackBar(content: Text('Imported into $installedGroup')),
            );
          }
        case 'libraryZip':
          await manageSources();
        case 'sources':
          final list = sourceChecklist(
            shelf.brushes.where((b) => shelf.custom.contains(b.id)),
          );
          await deliverExport(
            context,
            ExportDestination.files,
            'TipStroke source checklist.txt',
            utf8.encode(list),
            'text/plain',
          );
        case 'pack':
          await export(
            shelf.brushesIn(BrushPreferences.categorySection(row)),
            label: row,
          );
        case 'export':
        case 'share':
          await export([tip], share: key == 'share');
        case 'favorite':
          await action(() async {
            if (!shelf.favorites.remove(tip.id)) shelf.favorites.add(tip.id);
          });
          refresh = true;
        case 'report':
          await viewTipTest(context);
        case 'test':
          await testBrush(tip);
        case 'defaults':
          await testDefaults();
      }
    } catch (e) {
      error = e.toString();
    }
    if (!mounted) return;
    if (error != null) {
      ScaffoldMessenger.maybeOf(context)
          ?.showSnackBar(SnackBar(content: Text(error!)));
    }
    if (refresh) widget.changed();
  }

  @override
  Widget build(BuildContext context) {
    final tip = widget.tip;
    final row = widget.row;
    return PopupMenuButton<String>(
      tooltip: 'Manage library',
      enabled: !busy,
      icon: const TipIcon(Icons.folder_open),
      onSelected: choose,
      itemBuilder: (_) => [
        if (tipTest.value case final run?)
          PopupMenuItem(
            value: 'report',
            child: ListenableBuilder(
              listenable: run,
              builder: (_, _) => Text(run.label),
            ),
          ),
        if (tipTest.value?.active != true)
          const PopupMenuItem(
            value: 'compare',
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Compare brushes'),
                Text('Run test and share PDF', style: TextStyle(fontSize: 12)),
              ],
            ),
          ),
        const PopupMenuItem(value: 'create', child: Text('Create tip')),
        const PopupMenuItem(value: 'groups', child: Text('Manage tip groups')),
        const PopupMenuItem(
          value: 'import',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Import tip or pack'),
              Text('TipStroke or Procreate', style: TextStyle(fontSize: 12)),
            ],
          ),
        ),
        const PopupMenuItem(
          value: 'libraryZip',
          child: Text('Local source library'),
        ),
        if (shelf.brushes.any(
          (b) =>
              shelf.custom.contains(b.id) &&
              (sourceReference(b, false) != null ||
                  sourceReference(b, true) != null),
        ))
          const PopupMenuItem(
            value: 'sources',
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Source images'),
                Text(
                  'Missing masks only · TXT',
                  style: TextStyle(fontSize: 12),
                ),
              ],
            ),
          ),
        if (shelf.custom.isNotEmpty)
          const PopupMenuItem(
            value: 'bulk',
            child: Text('Delete multiple tips'),
          ),
        if (row.isNotEmpty)
          PopupMenuItem(value: 'pack', child: Text('Export $row pack')),
        if (shelf.hasHidden)
          const PopupMenuItem(value: 'restore', child: Text('Hidden tips')),
        const PopupMenuDivider(),
        PopupMenuItem(
          enabled: false,
          child: Text(tip.name, maxLines: 2, overflow: TextOverflow.ellipsis),
        ),
        const PopupMenuItem(value: 'membership', child: Text('Edit groups')),
        if (!widget.erasing && shelf.custom.contains(tip.id))
          const PopupMenuItem(value: 'edit', child: Text('Edit tip')),
        const PopupMenuItem(
          value: 'duplicate',
          child: Text('Duplicate and edit'),
        ),
        PopupMenuItem(
          value: 'favorite',
          enabled: !favoritesFull(tip),
          child: Text(
            shelf.favorites.contains(tip.id)
                ? 'Remove from favorites'
                : 'Add to favorites',
          ),
        ),
        const PopupMenuItem(value: 'share', child: Text('Share tip')),
        const PopupMenuItem(value: 'export', child: Text('Export tip')),
        PopupMenuItem(
          value: 'hide',
          enabled: shelf.brushesIn(null).length > 1,
          child: const Text('Hide tip'),
        ),
        if (shelf.custom.contains(tip.id))
          PopupMenuItem(
            value: 'delete',
            enabled: shelf.brushesIn(null).length > 1,
            child: const Text('Delete tip'),
          ),
        if (tipTest.value?.active != true) ...[
          const PopupMenuDivider(),
          const PopupMenuItem(
            value: 'visible',
            child: Text('Test visible tips'),
          ),
          const PopupMenuItem(
            value: 'test',
            child: Text('Test tip performance'),
          ),
          const PopupMenuItem(
            value: 'defaults',
            child: Text('Test default tips'),
          ),
        ],
      ],
    );
  }
}
