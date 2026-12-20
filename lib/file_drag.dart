import 'media_import.dart' show mediaId;
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'file_drops.dart';
import 'gallery_store.dart';
import 'gallery_export.dart';
import 'media_preferences.dart';

const _formats = {
  BatchFormat.png: 'public.png',
  BatchFormat.jpeg: 'public.jpeg',
  BatchFormat.editable: 'dev.tipstroke.project',
  BatchFormat.gif: 'com.compuserve.gif',
  BatchFormat.mp4: 'public.mpeg-4',
};

Future<void> chooseDragFormat(BuildContext context) =>
    MediaPreference.dragFormat.choose(
      context,
      title: 'Drag out as',
      values: _formats.keys.toList(),
      label: (v) => switch (v) {
        BatchFormat.editable => '${v.label} · May include original media and replay history',
        BatchFormat.mp4 => '${v.label} · Silent',
        _ => v.label,
      },
    );

Future<File> prepareDrag(
  GalleryProject project,
  BatchFormat format,
  Directory cache,
) async {
  final root = await Directory(
    '${cache.path}/tipstroke-drag',
  ).create(recursive: true);
  // Readers can still be copying after the initiating gesture has ended.
  final expiry = DateTime.now().subtract(const Duration(days: 1));
  await for (final entry in root.list(followLinks: false)) {
    if (entry is Directory && (await entry.stat()).modified.isBefore(expiry)) {
      try {
        await entry.delete(recursive: true);
      } on FileSystemException {
        /* Another cleanup won. */
      }
    }
  }
  final output = await encodeGallerySelection(
    [project],
    format,
    1080,
    (_, _) {},
  );
  final dir = await root.createTemp('copy-');
  return File('${dir.path}/${output.name}').writeAsBytes(output.bytes);
}

class FileDrag extends StatefulWidget {
  const FileDrag({super.key, required this.project, required this.child});
  final GalleryProject project;
  final Widget child;
  @override
  State<FileDrag> createState() => _FileDragState();
}

class _FileDragState extends State<FileDrag> {
  String? token;
  late Future<BatchFormat> format;

  Future<String?> prepare(BatchFormat value) async {
    try {
      return (await prepareDrag(
        widget.project,
        value,
        await getTemporaryDirectory(),
      )).path;
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Could not export: $e')));
      return null;
    }
  }

  void begin(PointerDownEvent event) async {
    final key = token = mediaId();
    format = MediaPreference.dragFormat.read().then(
      (name) =>
          _formats.keys.where((v) => v.name == name).firstOrNull ??
          BatchFormat.png,
    );
    if (!Platform.isIOS) return;
    final value = await format;
    if (!mounted || token != key) return;
    FileDrops.armed = (token: key, prepare: () => prepare(value));
    await FileDrops.channel.invokeMethod<void>('arm', {
      'name': '${safeExportName(widget.project.name)}.${value.ext}',
      'type': _formats[value],
      'token': key,
    });
  }

  void end() {
    if (Platform.isIOS && token != null && FileDrops.armed?.token == token) {
      FileDrops.armed = null;
      FileDrops.channel.invokeMethod<void>('arm');
    }
    token = null;
  }

  Future<void> start() async {
    final key = token;
    if (key == null) return;
    final value = await format;
    final path = await prepare(value);
    if (!mounted || key != token || path == null) return;
    try {
      final started = await FileDrops.channel.invokeMethod<bool>('drag', {
        'path': path,
        'mime': value.mime,
      });
      if (started != true) throw StateError('Drag unavailable');
    } catch (_) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('This device could not start a drag.')),
        );
    }
  }

  @override
  void dispose() {
    end();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: begin,
    onPointerUp: (_) => end(),
    onPointerCancel: (_) => end(),
    child: GestureDetector(
      onLongPress: Platform.isIOS ? null : start,
      child: widget.child,
    ),
  );
}
