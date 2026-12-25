// One fresh editor per mode resets Sketch's color sequence. All modes get
// identical ordered stylus events, warmups and undo, including random texture.
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/ink_mode.dart';
import 'package:ink_lab/sketch.dart';

import 'image_stamp_test.dart' show texturedTip;
import 'support/canvas_snapshot.dart';
import 'wet_paint_test.dart' show paintTip;

const modes = InkMode.values;
const kind = PointerDeviceKind.stylus;
const step = Duration(milliseconds: 16);

Future<void> settle(CanvasSnapshot view, [int cycles = 16]) async {
  for (int i = 0; i < cycles; i++) {
    await view.cycle();
  }
}

Uint8List snapshot(Sketch s) {
  final data = Uint32List(s.width * s.height);
  int k = 0;
  for (int y = 0; y < s.height; y++) {
    for (int x = 0; x < s.width; x++) {
      data[k++] = s.read(x, y);
    }
  }
  return data.buffer.asUint8List();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const enabled = bool.fromEnvironment('TIPSTROKE_INK_BENCH');
  testWidgets(
    'same stylus sequence, end to end and byte equality',
    (t) async {
      final dir = Directory.systemTemp.createTempSync('mode-baselines');
      addTearDown(() => dir.deleteSync(recursive: true));
      print(
        'MEASURE mode tip px repeat down_us firstFrame_us maxGap_us '
        'lift_us total_us callbackCount rssBefore_B rssSampleMax_B byteDiff finish_us',
      );
      for (final mode in modes) {
        final view = CanvasSnapshot(t);
        await view.open(Sketch(width: 1024, height: 768));
        final Sketch s = view.paper.widget.doc;
        final wet = (await t.runAsync(paintTip))!;
        final tex = (await t.runAsync(texturedTip))!;
        s
          ..tool = DrawingTool.pen
          ..inkMode = mode
          ..color = 0xff169d49;
        int contact = 0;
        for (final tip in [wet, tex]) {
          s.libraryBrush = tip;
          final name = tip == wet ? 'wet' : 'texture';
          for (int pass = -1; pass < 3; pass++) {
            for (final size in pass < 0 ? [1024] : [96, 1024, 65536]) {
              s.size = size.toDouble();
              await t.pump();
              expect(s.inkMode, mode);
              final a = view.screen(472, 354);
              final b = view.screen(522, 376);
              final c = view.screen(553, 349);
              final id = 100 + (++contact);
              final base = Duration(seconds: contact);
              final rss = ProcessInfo.currentRss;
              var high = rss;
              final w = Stopwatch();
              final gaps = <int>[];
              int last = 0;
              void frame(Duration _) {
                final now = w.elapsedMicroseconds;
                gaps.add(now - last);
                last = now;
                final sample = ProcessInfo.currentRss;
                if (sample > high) high = sample;
              }

              SchedulerBinding.instance.addPostFrameCallback(frame);
              w.start();
              await t.sendEventToBinding(
                PointerDownEvent(
                  pointer: id,
                  kind: kind,
                  position: a,
                  pressureMin: 0,
                  pressureMax: 1,
                  pressure: .83,
                  tilt: .23,
                  timeStamp: base,
                ),
              );
              final down = w.elapsedMicroseconds;
              await t.sendEventToBinding(
                PointerMoveEvent(
                  pointer: id,
                  kind: kind,
                  position: b,
                  delta: b - a,
                  pressureMin: 0,
                  pressureMax: 1,
                  pressure: .58,
                  tilt: .43,
                  timeStamp: base + const Duration(milliseconds: 5),
                ),
              );
              await t.sendEventToBinding(
                PointerMoveEvent(
                  pointer: id,
                  kind: kind,
                  position: c,
                  delta: c - b,
                  pressureMin: 0,
                  pressureMax: 1,
                  pressure: .96,
                  tilt: .12,
                  timeStamp: base + const Duration(milliseconds: 10),
                ),
              );
              await t.pump(step);
              final liftStart = w.elapsedMicroseconds;
              await t.sendEventToBinding(
                PointerUpEvent(
                  pointer: id,
                  kind: kind,
                  position: c,
                  timeStamp: base + const Duration(milliseconds: 18),
                ),
              );
              final lift = w.elapsedMicroseconds - liftStart;
              int? finish = s.wetStroke ? null : lift;
              do {
                SchedulerBinding.instance.addPostFrameCallback(frame);
                await t.pump(step);
              } while (s.wetStroke && gaps.length < 500);
              final total = w.elapsedMicroseconds;
              finish ??= total - liftStart;
              w.stop();
              expect(s.wetStroke, false);
              expect(s.undoCount, 1);
              final data = snapshot(s);
              expect(data.any((v) => v != 0), isTrue);
              final f = File('${dir.path}/$name-$size-$pass');
              int diff = 0;
              if (mode == InkMode.baseline) {
                f.writeAsBytesSync(data);
              } else {
                final old = f.readAsBytesSync();
                expect(data.length, old.length);
                for (int i = 0; i < old.length; i++) {
                  if (old[i] != data[i]) diff++;
                }
              }
              final first = gaps.first;
              gaps.sort();
              print(
                'MEASURE ${mode.name} $name $size $pass $down $first '
                '${gaps.last} $lift $total ${gaps.length} $rss $high $diff $finish',
              );
              expect(diff, 0, reason: '${mode.name} $name $size $pass');
              s.undo();
              expect(s.tiles, isEmpty);
              await settle(view);
            }
          }
        }
        await settle(view, 40);
        await view.close();
      }
    },
    skip: !enabled,
    timeout: Timeout(Duration(minutes: 4)),
  );

  testWidgets(
    'separate actual first frame feedback capture',
    (t) async {
      for (final mode in modes) {
        final view = CanvasSnapshot(t);
        await view.open(Sketch(width: 1024, height: 768));
        final Sketch s = view.paper.widget.doc;
        final tip = (await t.runAsync(paintTip))!;
        s
          ..tool = DrawingTool.pen
          ..inkMode = mode
          ..libraryBrush = tip
          ..size = 65536
          ..color = 0xff16dc31;
        await settle(view, 4);
        final center = view.screen(512, 384);
        // Read the already submitted layer, without pumping the next frame.
        Future<void> capture(String phase) async {
          final layer = t.renderObject<RenderRepaintBoundary>(
            find.byKey(view.boundaryKey),
          );
          final local = layer.globalToLocal(center);
          final count = await t.runAsync(() async {
            final img = await (layer.debugLayer! as OffsetLayer).toImage(
              Rect.fromCenter(center: local, width: 64, height: 64),
            );
            final bytes = (await img.toByteData())!.buffer.asUint8List();

            img.dispose();
            int green = 0;
            for (int i = 0; i < bytes.length; i += 4) {
              if (bytes[i + 1] > bytes[i] + 18 &&
                  bytes[i + 1] > bytes[i + 2] + 18)
                green++;
            }
            return green;
          });
          print('VISIBLE ${mode.name} $phase centerGreen=$count/4096');
        }

        await capture('before');
        final pen = await t.startGesture(center, kind: kind);
        await t.pump(step);
        await capture('first');
        await pen.up();
        int n = 0;
        do {
          await t.pump(step);
        } while (s.wetStroke && ++n < 500);
        expect(s.wetStroke, false);
        await settle(view, 16);
        await capture('drained');
        expect(s.read(512, 384), isNot(0));
        s.undo();
        await settle(view, 14);
        await view.close();
      }
    },
    skip: !enabled,
    timeout: Timeout(Duration(minutes: 2)),
  );
}
