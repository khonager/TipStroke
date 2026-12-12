import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:tipstroke_media/tipstroke_media.dart';

import 'package:ink_lab/gesture_options.dart';
import 'package:ink_lab/mp4_export.dart';
import 'package:ink_lab/tablet_buttons.dart';

void main() {
  testWidgets(
    'binds driver shortcuts and GTK pad buttons in the same editor preferences',
    (tester) async {
      final gestures = GestureOptions();
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => addTabletButton(context, gestures),
              child: const Text('Bind'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Bind'));
      await tester.pumpAndSettle();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.f9);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Bind'));
      await tester.pumpAndSettle();
      await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        'dev.tipstroke/pad',
        const StandardMessageCodec().encodeMessage(3),
        (_) {},
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Redo'));
      await tester.pumpAndSettle();
      final restored = GestureOptions()..restore(gestures.toJson());
      expect(restored.tabletButtons, {
        'Ctrl + F9': PenShortcut.undo,
        'Pad button 4': PenShortcut.redo,
      });
    },
  );

  final hasTools =
      Platform.isLinux &&
      ['ffmpeg', 'ffprobe'].every(
        (name) => (Platform.environment['PATH'] ?? '')
            .split(':')
            .any((dir) => File('$dir/$name').existsSync()),
      );
  test(
    'Linux MP4 preserves odd canvases, frame timing and the held last frame',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      final dir = await Directory.systemTemp.createTemp(
        'tipstroke-linux-codec-',
      );
      try {
        final file = File('${dir.path}/test.mp4');
        Uint8List solid(int r, int b) => Uint8List.fromList([
          for (int i = 0; i < 17 * 19; i++) ...[r, 0, b, 255],
        ]);
        await writeMp4(
          file,
          width: 17,
          height: 19,
          fps: 2,
          frames: Stream.fromIterable([solid(255, 0), solid(0, 255)]),
        );
        final info = await MediaDecoder.videoInfo(file.path);
        expect((info.width, info.height, info.durationMs), (18, 20, 1000));
        final first = img.decodePng(
          await MediaDecoder.frame(file.path, 0, 10),
        )!;
        final last = img.decodePng(
          await MediaDecoder.frame(file.path, 999, 10),
        )!;
        expect(last.height, 10);
        expect(first.getPixel(3, 3).r, greaterThan(230));
        expect(last.getPixel(3, 3).b, greaterThan(230));
      } finally {
        debugDefaultTargetPlatformOverride = null;
        await dir.delete(recursive: true);
      }
    },
    skip: !hasTools,
  );
}
