import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'tip_icon.dart';
import 'package:flutter/services.dart';
import 'share_activity.dart';
import 'media_preferences.dart';
import 'package:share_plus/share_plus.dart';

enum ExportDestination { ask, library, files, share, downloads }

const _saveChoices = [
  ExportDestination.ask,
  ExportDestination.library,
  ExportDestination.files,
];

String get _library =>
    defaultTargetPlatform == TargetPlatform.iOS ? 'Photos' : 'Gallery';
String exportDestinationLabel(ExportDestination value) => switch (value) {
  ExportDestination.ask => 'Ask every time',
  ExportDestination.library => _library,
  ExportDestination.files => 'Files',
  ExportDestination.share => 'Share',
  ExportDestination.downloads => 'Save to Downloads',
};

String exportBaseName(String value) {
  final safe = value.replaceAll(RegExp(r'[/\\\x00-\x1f:*?"<>|]'), '_').trim();
  return safe.isEmpty ? 'Drawing' : safe;
}

Future<ExportDestination> _preference() async =>
    _saveChoices.asNameMap()[await MediaPreference.exportDestination.read()] ??
    ExportDestination.ask;

Future<void> showExportSettings(BuildContext context) =>
    MediaPreference.exportDestination.choose(
      context,
      title: 'Export destination',
      values: _saveChoices,
      label: exportDestinationLabel,
    );

Future<ExportDestination?> chooseExportDestination(
  BuildContext context,
  String mime, {
  bool offerVerifiedDownload = false,
}) async {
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
        if (offerVerifiedDownload &&
            defaultTargetPlatform == TargetPlatform.android)
          ListTile(
            leading: const TipIcon(Icons.download_outlined),
            title: Text(exportDestinationLabel(ExportDestination.downloads)),
            subtitle: const Text('Downloads/TipStroke'),
            onTap: () => Navigator.pop(ctx, ExportDestination.downloads),
          ),
        for (final value in [
          ExportDestination.library,
          ExportDestination.files,
        ])
          ListTile(
            leading: TipIcon(
              value == ExportDestination.library
                  ? Icons.photo_library_outlined
                  : Icons.folder_outlined,
            ),
            title: Text(exportDestinationLabel(value)),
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
  if (defaultTargetPlatform == TargetPlatform.android &&
      (mime == 'application/json' || mime == 'text/plain' ||
       mime == 'application/pdf' || mime == 'application/zip')) {
    if (bytes.isEmpty) throw const FileSystemException('Empty export');
    final folder = await Directory.systemTemp.createTemp('tipstroke-document-');
    try {
      final file = await File('${folder.path}/document').writeAsBytes(bytes, flush: true);
      if (!context.mounted) return false;
      return await deliverExportFile(context, ExportDestination.files, file,
          name, mime, verifyAndroidBytes: bytes.length);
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

/// Save a fresh scoped Downloads item. The native receipt is issued only
/// after publishing, reopening and comparing the destination twice.
Future<({String name, int bytes})> saveVerifiedDownload(
  File source, String name, String mime, int expected,
) async {
  if (defaultTargetPlatform != TargetPlatform.android ||
      expected <= 0 || await source.length() != expected) {
    throw const FileSystemException('Invalid download');
  }
  final receipt = await const MethodChannel('dev.tipstroke/media')
      .invokeMapMethod<String, dynamic>('saveDownloadFromPath', {
        'name': name,
        'mime': mime,
        'path': source.path,
        'verifyBytes': expected,
      });
  final saved = receipt?['name'];
  if (saved is! String || saved.trim().isEmpty || receipt?['bytes'] != expected) {
    throw const FileSystemException('Unverified download');
  }
  return (name: saved, bytes: expected);
}

/// The export is already on disk. Mobile pickers and media libraries
/// receive the source path and copy from disk while the caller keeps it alive.
Future<bool> deliverExportFile(
  BuildContext context,
  ExportDestination destination,
  File file,
  String name,
  String mime, {
  int? verifyAndroidBytes,
  void Function(int reportedBytes)? onSizeConflict,
}) async {
  const media = MethodChannel('dev.tipstroke/media');
  final args = {
    'path': file.path,
    'name': name,
    'mime': mime,
    // Photos and Files both decode a string-only dictionary on iOS. Even
    // an unused numeric key makes Swift reject the entire file descriptor.
    if (defaultTargetPlatform == TargetPlatform.android &&
        verifyAndroidBytes != null)
      'verifyBytes': verifyAndroidBytes,
  };
  if (destination == ExportDestination.share) {
    return shareExportFiles(context, [XFile(file.path, mimeType: mime)]);
  }
  if (destination == ExportDestination.library) {
    try {
      await media.invokeMethod<void>('saveToLibrary', args);
      _reportLibrarySave(context);
      return true;
    } on PlatformException catch (error) {
      if (!await _offerFiles(context, error)) return false;
    }
  }
  if (defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS) {
    final result = await media.invokeMethod<Object?>('saveFileFromPath', args);
    if (result is Map && defaultTargetPlatform == TargetPlatform.android &&
        verifyAndroidBytes != null && verifyAndroidBytes > 0 &&
        result['verifiedBytes'] == verifyAndroidBytes &&
        result['reportedBytes'] is int && result['reportedBytes'] >= 0 &&
        result['reportedBytes'] != verifyAndroidBytes) {
      onSizeConflict?.call(result['reportedBytes'] as int);
      return true;
    }
    return result == true;
  }
  return await FilePicker.saveFile(
        fileName: name,
        bytes: await file.readAsBytes(),
        mimeType: mime,
      ) !=
      null;
}

Future<bool> shareExportFiles(BuildContext context, List<XFile> files) async {
  if (defaultTargetPlatform == TargetPlatform.linux) {
    return await const MethodChannel('dev.tipstroke/desktop').invokeMethod<bool>(
      'shareFiles', [for (final file in files) file.path],
    ) ?? false;
  }
  final box = context.findRenderObject() as RenderBox;
  final center = box.localToGlobal(box.size.center(Offset.zero));
  final result = await SharePlus.instance.share(
    ShareParams(
      files: files,
      sharePositionOrigin: Rect.fromCenter(center: center, width: 1, height: 1),
    ),
  );
  if (files.any((f) =>
      !f.name.endsWith('.tipbrush') && !f.name.endsWith('.tipbrushpack'))) {
    await noteArtworkShare(result);
  }
  return result.status != ShareResultStatus.dismissed;
}

void _reportLibrarySave(BuildContext context) {
  if (!context.mounted) return;
  final media = MediaQuery.of(context);
  ScaffoldMessenger.maybeOf(context)?.showSnackBar(
    SnackBar(
      content: Text('Saved to $_library', textAlign: TextAlign.center),
      width: media.textScaler.scale(196),
      behavior: SnackBarBehavior.floating,
      hitTestBehavior: HitTestBehavior.deferToChild,
      duration: const Duration(seconds: 2),
    ),
    snackBarAnimationStyle: media.disableAnimations
        ? AnimationStyle.noAnimation
        : const AnimationStyle(
            duration: Duration(milliseconds: 160),
            reverseDuration: Duration(milliseconds: 120),
          ),
  );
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
  Future<File> Function() makeArchive,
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
  return deliverExportFile(
    context,
    ExportDestination.files,
    data,
    'Drawings.zip',
    'application/zip',
  );
}
