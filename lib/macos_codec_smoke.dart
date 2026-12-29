import 'dart:convert';
import 'dart:io';
import 'dart:ui' show Offset;

import 'package:ffmpeg_kit_flutter_new_min/ffprobe_kit.dart';

import 'motion_export.dart';
import 'progress_recording.dart';
import 'sketch.dart';

/// Extracted-app smoke test only. Never read or modify the open project.
Future<void> verifyMacCodec() async {
  final dir = await Directory.systemTemp.createTemp('tipstroke-video-check-');
  try {
    final doc = Sketch(width: 320, height: 240)
      ..tool = DrawingTool.pen
      ..size = 24;
    final recording = ProgressRecording(Directory('${dir.path}/replay'));
    await recording.open(doc);
    for (var i = 0; i < 11; i++) {
      if (i == 6) doc.addLayer();
      doc
        ..color = i < 6 ? 0xffff0000 : 0xff0000ff
        ..start(Offset(40.0 + i * 19, 120), 1, 0, 0)
        ..finish();
      recording.capture(doc);
    }
    await recording.drained;
    if (recording.count != 12) throw StateError('Incomplete recording');
    final source = progressSource(
      recording,
      doc.width,
      doc.height,
      timing: ReplayTiming.toolbar(recording.count, full: true, speed: 4),
    );
    final file = File('${dir.path}/Replay ü.mp4');
    stderr.writeln('TIPSTROKE_MAC_RECORDING_READY');
    await writeClipMp4(file, source);
    stderr.writeln('TIPSTROKE_MAC_MP4_READY');
    final probe = await FFprobeKit.executeWithArguments([
      '-v',
      'error',
      '-select_streams',
      'v:0',
      '-count_frames',
      '-show_entries',
      'stream=codec_name,width,height,nb_read_frames,avg_frame_rate:format=duration',
      '-of',
      'json',
      file.path,
    ]);
    if ((await probe.getReturnCode())?.getValue() != 0) {
      throw StateError('Unable to probe replay');
    }
    final info = jsonDecode(await probe.getOutput() ?? '') as Map;
    final video = (info['streams'] as List).single as Map;
    final seconds = double.parse(info['format']['duration'] as String);
    if (video['codec_name'] != 'h264' ||
        video['width'] != doc.width ||
        video['height'] != doc.height ||
        video['nb_read_frames'] != '12' ||
        video['avg_frame_rate'] != '48/1' ||
        !seconds.isFinite ||
        (seconds - .25).abs() > .01) {
      throw StateError('Unexpected video properties: $video ($seconds s)');
    }
  } finally {
    await dir.delete(recursive: true);
  }
  stderr.writeln('TIPSTROKE_MAC_CODEC_READY');
}
