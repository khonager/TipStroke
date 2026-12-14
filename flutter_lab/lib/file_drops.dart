import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'brush_exchange.dart';
import 'brush_preferences.dart';
import 'media_import.dart';

enum DropKind { photo, clip, brushes, project }

class DroppedFile {
  DroppedFile(this.file);
  final File file;
  String get name => file.uri.pathSegments.last;
  DropKind get kind {
    final suffix = name.split('.').last.toLowerCase();
    if (const {'tipstroke', 'zip', 'bin'}.contains(suffix)) return DropKind.project;
    if (suffix == 'tipbrush' || suffix == 'tipbrushpack')
      return DropKind.brushes;
    if (isMotionFile(suffix)) return DropKind.clip;
    if (const {
      'png',
      'jpg',
      'jpeg',
      'webp',
      'bmp',
      'heic',
      'heif',
      'avif',
      'tif',
      'tiff',
    }.contains(suffix))
      return DropKind.photo;
    throw const FormatException(
      'Drop a photo, video, GIF, drawing or tip pack.',
    );
  }

  Future<Uint8List> photo() async {
    if (await file.length() > 128 * 1024 * 1024)
      throw const FormatException('Photo exceeds 128 MiB.');
    return file.readAsBytes();
  }

  Future<int> install(BrushPreferences prefs) async {
    if (await file.length() > maxBrushFileBytes)
      throw const FormatException('Brush pack exceeds 32 MB.');
    final pack = await compute(decodeBrushFile, await file.readAsBytes());
    final count = prefs.installPack(pack).length;
    await prefs.save();
    return count;
  }
}

typedef ReceiveFiles = Future<void> Function(List<DroppedFile>);

/// Only a visible route may accept a drop. Never send a drop through a
/// modal, the vault, or a changing page to the drawing underneath it.
class FileDrops {
  static const channel = MethodChannel('dev.tipstroke/files');
  static final _targets = <BuildContext, ReceiveFiles>{};
  static bool _receiving = false;
  static ({String token, Future<String?> Function() prepare})? armed;

  static void register(BuildContext context, ReceiveFiles receive) {
    _targets[context] = receive;
    channel.setMethodCallHandler(_dispatch);
  }

  static void remove(BuildContext context) {
    _targets.remove(context);
    if (_targets.isEmpty) channel.setMethodCallHandler(null);
  }

  static Future<String?> _dispatch(MethodCall call) async {
    if (call.method == "prepare") {
      final source = armed;
      if (source == null || call.arguments != source.token) return null;
      armed = null;
      return source.prepare();
    }
    final target = _targets.keys
        .toList()
        .reversed
        .where((c) => c.mounted && ModalRoute.of(c)?.isCurrent == true)
        .firstOrNull;
    if (target == null) return null;
    final messenger = ScaffoldMessenger.maybeOf(target);
    try {
      if (_receiving)
        throw const FormatException('Finish the current import first.');
      if (call.method != 'drop')
        throw const FormatException('Could not read the dropped file.');
      final files = (call.arguments as List)
          .cast<String>()
          .map((p) => DroppedFile(File(p)))
          .toList();
      if (files.isEmpty) throw const FormatException('Drop a local file.');
      _receiving = true;
      try {
        await _targets[target]!(files);
      } finally {
        _receiving = false;
      }
    } catch (e) {
      if (messenger?.mounted == true) {
        messenger!.showSnackBar(
          SnackBar(
            content: Text(e is FormatException ? e.message : 'Drop failed: $e'),
          ),
        );
      }
    }
    return null;
  }
}
