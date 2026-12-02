import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

enum ExportDestination { ask, library, files, share }

const _saveChoices = [
  ExportDestination.ask,
  ExportDestination.library,
  ExportDestination.files,
];

String get _library =>
    defaultTargetPlatform == TargetPlatform.iOS ? 'Photos' : 'Gallery';
String _label(ExportDestination value) => switch (value) {
  ExportDestination.ask => 'Ask every time',
  ExportDestination.library => _library,
  ExportDestination.files => 'Files',
  ExportDestination.share => 'Share',
};

Future<File> _setting() async => File(
  '${(await getApplicationSupportDirectory()).path}/tipstroke-export-destination',
);

Future<ExportDestination> _preference() async {
  try {
    final name = await (await _setting()).readAsString();
    return _saveChoices.asNameMap()[name] ?? ExportDestination.ask;
  } on FileSystemException {
    return ExportDestination.ask;
  } on FormatException {
    return ExportDestination.ask;
  }
}

Future<void> showExportSettings(BuildContext context) async {
  final previous = await _preference();
  if (!context.mounted) return;
  final choice = await showDialog<ExportDestination>(
    context: context,
    builder: (ctx) => SimpleDialog(
      title: const Text('Export destination'),
      children: [
        for (final value in _saveChoices)
          ListTile(
            title: Text(_label(value)),
            selected: value == previous,
            trailing: value == previous ? const Icon(Icons.check) : null,
            onTap: () => Navigator.pop(ctx, value),
          ),
      ],
    ),
  );
  if (choice == null || choice == previous) return;
  try {
    final file = await _setting();
    final staging = await file.parent.createTemp('tipstroke-export-pref-');
    try {
      final draft = File('${staging.path}/destination');
      await draft.writeAsString(choice.name, flush: true);
      await draft.rename(file.path);
    } finally {
      await staging.delete(recursive: true);
    }
  } on FileSystemException {
    if (context.mounted) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(
          content: Text('Could not save your export destination.'),
        ),
      );
    }
  }
}

Future<ExportDestination?> chooseExportDestination(
  BuildContext context,
  String mime,
) async {
  if ((!mime.startsWith('image/') && !mime.startsWith('video/')) ||
      ![
        TargetPlatform.android,
        TargetPlatform.iOS,
      ].contains(defaultTargetPlatform)) {
    return ExportDestination.files;
  }
  final value = await _preference();
  if (!context.mounted) return null;
  if (value != ExportDestination.ask) return value;
  return showDialog<ExportDestination>(
    context: context,
    builder: (ctx) => SimpleDialog(
      title: const Text('Save export to'),
      children: [
        for (final value in [
          ExportDestination.library,
          ExportDestination.files,
        ])
          ListTile(
            leading: Icon(
              value == ExportDestination.library
                  ? Icons.photo_library_outlined
                  : Icons.folder_outlined,
            ),
            title: Text(_label(value)),
            onTap: () => Navigator.pop(ctx, value),
          ),
        SimpleDialogOption(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Cancel'),
        ),
      ],
    ),
  );
}

Future<bool> deliverExport(
  BuildContext context,
  ExportDestination destination,
  String name,
  Uint8List bytes,
  String mime,
) async {
  if (destination == ExportDestination.library ||
      destination == ExportDestination.share) {
    final folder = await Directory.systemTemp.createTemp('tipstroke-export-');
    try {
      final safe = name.replaceAll(RegExp(r'[/\\\x00-\x1f]'), '_');
      final file = await File('${folder.path}/$safe').writeAsBytes(bytes);
      if (destination == ExportDestination.share) {
        if (!context.mounted) return false;
        return await shareExportFiles(context, [
          XFile(file.path, mimeType: mime),
        ]);
      }
      await const MethodChannel('dev.tipstroke/media').invokeMethod<void>(
        'saveToLibrary',
        {'path': file.path, 'name': safe, 'mime': mime},
      );
      _reportLibrarySave(context);
      return true;
    } on PlatformException catch (error) {
      if (destination == ExportDestination.share) rethrow;
      if (!await _offerFiles(context, error)) return false;
    } finally {
      await folder.delete(recursive: true);
    }
  }
  return await FilePicker.saveFile(
        fileName: name,
        bytes: bytes,
        mimeType: mime,
      ) !=
      null;
}

Future<bool> shareExportFiles(BuildContext context, List<XFile> files) async {
  final box = context.findRenderObject() as RenderBox;
  final center = box.localToGlobal(box.size.center(Offset.zero));
  final result = await SharePlus.instance.share(
    ShareParams(
      files: files,
      sharePositionOrigin: Rect.fromCenter(center: center, width: 1, height: 1),
    ),
  );
  return result.status != ShareResultStatus.dismissed;
}

void _reportLibrarySave(BuildContext context) {
  if (context.mounted)
    ScaffoldMessenger.maybeOf(
      context,
    )?.showSnackBar(SnackBar(content: Text('Saved to $_library')));
}

Future<bool> _offerFiles(BuildContext context, PlatformException error) async {
  if (!context.mounted) return false;
  final fallback = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text('Could not save to $_library'),
      content: Text(error.message ?? 'You can save the same export to Files.'),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('Save to Files'),
        ),
      ],
    ),
  );
  return fallback == true;
}

Future<bool> deliverLibraryBatch(
  BuildContext context,
  List<Map<String, String>> files,
  Future<Uint8List> Function() makeArchive,
) async {
  try {
    await const MethodChannel(
      'dev.tipstroke/media',
    ).invokeMethod<void>('saveBatchToLibrary', {'files': files});
    _reportLibrarySave(context);
    return true;
  } on PlatformException catch (error) {
    if (!await _offerFiles(context, error)) return false;
  }
  final data = await makeArchive();
  if (!context.mounted) return false;
  return deliverExport(
    context,
    ExportDestination.files,
    'Drawings.zip',
    data,
    'application/zip',
  );
}
