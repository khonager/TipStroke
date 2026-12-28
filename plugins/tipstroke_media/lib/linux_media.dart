import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'desktop_tools.dart';

/// Desktop uses local FFmpeg tools on demand. No service runs at startup.
class LinuxMedia {
  static Future<ProcessResult> _run(
    DesktopTool tool,
    List<String> arguments, {
    bool binary = false,
  }) async {
    final result = await Process.run(
      await tool.resolve(),
      arguments,
      stdoutEncoding: binary ? null : utf8,
    );
    if (result.exitCode != 0)
      throw FormatException(
        'Could not read the video: ${result.stderr.toString().trim()}',
      );
    return result;
  }

  static Future<Map<String, num>> info(String path) async {
    final result = await _run(DesktopTool.ffprobe, [
      '-v',
      'error',
      '-protocol_whitelist',
      'file,pipe',
      '-select_streams',
      'v:0',
      '-show_entries',
      'stream=width,height,avg_frame_rate:stream_side_data=rotation:format=duration',
      '-of',
      'json',
      '-i',
      File(path).absolute.path,
    ]);
    final data = jsonDecode(result.stdout as String) as Map;
    final streams = data['streams'] as List;
    if (streams.isEmpty) throw const FormatException('No video track found.');
    final video = streams.first as Map;
    final sideData = video['side_data_list'] as List? ?? [];
    final rotation =
        sideData
            .whereType<Map>()
            .map((v) => v['rotation'])
            .whereType<num>()
            .firstOrNull ??
        0;
    final turned = rotation.round().abs() % 180 == 90;
    final rate = (video['avg_frame_rate'] as String? ?? '').split('/');
    final duration = double.tryParse(
      data['format']?['duration']?.toString() ?? '',
    );
    if (duration == null || !duration.isFinite || duration <= 0)
      throw const FormatException('Invalid video duration.');
    return {
      'width': video[turned ? 'height' : 'width'] as int,
      'height': video[turned ? 'width' : 'height'] as int,
      'durationMs': (duration * 1000).round(),
      if (rate.length == 2 &&
          double.tryParse(rate.last) != null &&
          double.parse(rate.last) > 0)
        'frameRate':
            (double.tryParse(rate.first) ?? 0) / double.parse(rate.last),
    };
  }

  static Future<Uint8List> frame(String path, int ms, int edge) async {
    if (edge < 1 || edge > 8192 || ms < 0)
      throw ArgumentError('Invalid frame request');
    final scale =
        "scale=w='min(iw,$edge)':h='min(ih,$edge)':force_original_aspect_ratio=decrease";
    final input = [
      '-i',
      File(path).absolute.path,
      '-map',
      '0:v:0',
      '-vf',
      scale,
    ];
    const flags = [
      '-nostdin',
      '-v',
      'error',
      '-protocol_whitelist',
      'file,pipe',
    ];
    final result = await _run(DesktopTool.ffmpeg, [
      ...flags,
      '-ss',
      (ms / 1000).toStringAsFixed(3),
      ...input,
      '-frames:v',
      '1',
      '-f',
      'image2pipe',
      '-c:v',
      'png',
      'pipe:1',
    ], binary: true);
    final bytes = result.stdout as Uint8List;
    if (bytes.isNotEmpty) return bytes;
    // A seek during the last frame can land beyond its presentation timestamp.
    // Keep only the final decoded image, including for variable-frame-rate clips.
    final scratch = await Directory.systemTemp.createTemp(
      'tipstroke-last-frame-',
    );
    try {
      final last = File('${scratch.path}/last.png');
      await _run(DesktopTool.ffmpeg, [
        ...flags,
        '-sseof',
        '-1',
        ...input,
        '-update',
        '1',
        last.path,
      ]);
      return await last.readAsBytes();
    } finally {
      await scratch.delete(recursive: true);
    }
  }
}
