import 'dart:io';

import 'package:flutter/material.dart';
import 'tip_icon.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

enum MediaPreference {
  dragFormat("tipstroke-drag-format"),
  importPicker('tipstroke-import-picker'),
  exportDestination('tipstroke-export-destination');

  const MediaPreference(this.fileName);
  final String fileName;

  Future<File> get _file async =>
      File('${(await getApplicationSupportDirectory()).path}/$fileName');

  Future<String?> read() async {
    try {
      return await (await _file).readAsString();
    } on FileSystemException {
      return null;
    } on FormatException {
      return null;
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    } on MissingPlatformDirectoryException {
      return null;
    }
  }

  Future<void> choose<T extends Enum>(
    BuildContext context, {
    required String title,
    required List<T> values,
    required String Function(T) label,
  }) async {
    final previous = values.asNameMap()[await read()] ?? values.first;
    if (!context.mounted) return;
    final choice = await showDialog<T>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text(title),
        children: [
          for (final v in values)
            ListTile(
              title: Text(label(v)),
              selected: v == previous,
              trailing: v == previous ? const TipIcon(Icons.check) : null,
              onTap: () => Navigator.pop(ctx, v),
            ),
        ],
      ),
    );
    if (choice == null || choice == previous) return;
    try {
      final file = await _file;
      final staging = await file.parent.createTemp('$fileName-');
      try {
        final draft = File('${staging.path}/preference');
        await draft.writeAsString(choice.name, flush: true);
        await draft.rename(file.path);
      } finally {
        await staging.delete(recursive: true);
      }
    } on Exception {
      if (context.mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(
            content: Text('Could not save the ${title.toLowerCase()} setting.'),
          ),
        );
      }
    }
  }
}
