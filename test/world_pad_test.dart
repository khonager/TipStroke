import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;
import 'dart:typed_data';

import 'package:flutter/gestures.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/world/world_book.dart';
import 'package:ink_lab/world/world_pad.dart';

const _middle = Offset(400, 300);
const _color = 0xff1133cc;

class _Surface {
  _Surface(this.tester, this.book);
  final WidgetTester tester;
  final WorldBook book;
  final key = GlobalKey<WorldPadState>();
  final shot = GlobalKey();
  final events = <String>[];
  final errors = <Object>[];
  final times = <String, int>{};
  final watch = Stopwatch()..start();
  WorldPadState get state => key.currentState!;
  List get marks => jsonDecode(book.checkpoint())['contacts'] as List;

  Future<void> mount({
    bool wash = false,
    Offset center = Offset.zero,
    double zoom = 1,
    double width = 16,
    int color = _color,
  }) async {
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(devicePixelRatio: 2),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: Center(
            child: SizedBox(
              width: 320,
              height: 240,
              child: RepaintBoundary(
                key: shot,
                child: WorldPad(
                  book: book,
                  key: key,
                  wash: wash,
                  width: width,
                  color: color,
                  initialCenter: center,
                  initialZoom: zoom,
                  onError: errors.add,
                  onEvent: (event, id) {
                    events.add('$event$id');
                    times['$event$id'] = watch.elapsedMicroseconds;
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  Future<void> settle() async {
    for (int i = 0; i < 250; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      if (!state.pending && !state.refreshing && !book.busy) {
        await tester.pump();
        return;
      }
      // Yield to actual tile decode, Picture.toImage and the wash worker.
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 4)),
      );
    }
    fail('Surface did not settle: $events $errors');
  }

  Future<int> centerPixel() async {
    final boundary =
        shot.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    return (await tester.runAsync(() async {
      final image = await boundary.toImage();
      try {
        final bytes = (await image.toByteData(
          format: ui.ImageByteFormat.rawStraightRgba,
        ))!;
        return bytes.getUint32((image.width * 120 + 160) * 4);
      } finally {
        image.dispose();
      }
    }))!;
  }
}

class _Gate extends WorldBook {
  final gate = Completer<void>();
  final regions = <Rect>[];
  @override
  Future<ui.Picture> view(Rect area, double pixelsPerUnit) async {
    regions.add(area);
    if (regions.length == 1) await gate.future;
    return super.view(area, pixelsPerUnit);
  }
}

void main() {
  testWidgets(
    'Held Wash transports blue across the tile boundary under pen geometry',
    (t) async {
      Future<ByteData> paint(bool crossed) async {
        final b = WorldBook();
        addTearDown(b.dispose);
        final s = _Surface(t, b);
        Future<ByteData> pixels() async {
          final boundary =
              s.shot.currentContext!.findRenderObject()!
                  as RenderRepaintBoundary;
          return (await t.runAsync(() async {
            final image = await boundary.toImage();
            try {
              return (await image.toByteData(
                format: ui.ImageByteFormat.rawStraightRgba,
              ))!;
            } finally {
              image.dispose();
            }
          }))!;
        }

        Future<void> ready(int count) async {
          for (int i = 0; i < 500; i++) {
            await t.pump(const Duration(milliseconds: 12));
            if (s.events.where((e) => e == 'washReady3').length >= count)
              return;
            await t.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 4)),
            );
          }
          fail('No wet frame while held: ${s.events} ${s.errors}');
        }

        await s.mount(wash: true, width: 86, color: 0xff001cff);
        await s.settle();
        final x = crossed ? -28.0 : -145.0;
        final blue = await t.startGesture(_middle + Offset(x, -65));
        await blue.moveBy(
          const Offset(0, 130),
          timeStamp: const Duration(milliseconds: 100),
        );
        await blue.up();
        await s.settle();
        await s.mount(width: 5, color: 0xff202028);
        final pen = await t.startGesture(_middle + const Offset(41, -40));
        await pen.moveBy(const Offset(0, 80));
        await pen.up();
        await s.settle();
        final before = await pixels();
        await s.mount(wash: true, width: 46, color: 0xffff1800);
        final red = await t.startGesture(_middle + const Offset(-77, 0));
        await red.moveBy(
          const Offset(78, 0),
          timeStamp: const Duration(milliseconds: 40),
        );
        await ready(1);
        final mid = await pixels();
        expect(s.state.drawing, isTrue);
        expect(b.length, 2);
        expect(
          mid.getUint32((120 * 320 + 145) * 4),
          isNot(before.getUint32((120 * 320 + 145) * 4)),
        );
        final n = s.events.where((e) => e == 'washReady3').length;
        await red.moveBy(
          const Offset(111, 0),
          timeStamp: const Duration(milliseconds: 90),
        );
        await ready(n + 1);
        final held = await pixels();
        expect(
          held.getUint32((120 * 320 + 201) * 4),
          before.getUint32((120 * 320 + 201) * 4),
        );
        expect(
          held.getUint32((120 * 320 + 246) * 4),
          isNot(mid.getUint32((120 * 320 + 246) * 4)),
        );
        expect(b.length, 2);
        await red.up();
        await t.pump();
        final lifted = await pixels();
        await s.settle();
        final committed = await pixels();
        var maxError = 0, total = 0, changed = 0;
        for (int i = 0; i < held.lengthInBytes; i++) {
          final error = (held.getUint8(i) - committed.getUint8(i)).abs();
          if (error > maxError) maxError = error;
          if (before.getUint8(i) != committed.getUint8(i)) changed++;
          total += error;
          if ((lifted.getUint8(i) - committed.getUint8(i)).abs() > 3) {
            fail(
              'Unexpected change during lift at $i, before=${before.getUint8(i)}, held=${held.getUint8(i)}, lifted=${lifted.getUint8(i)}, committed=${committed.getUint8(i)}',
            );
          }
        }
        debugPrint(
          'WASH_FRAME crossing=$crossed max=$maxError total=$total changed=$changed callbacks=${s.times}',
        );
        expect(maxError, lessThanOrEqualTo(3));
        expect(changed, greaterThan(3000));
        expect(b.length, 3);
        expect(s.errors, isEmpty);
        final undo = b.undo();
        await s.settle();
        await undo;
        expect(
          listEquals(
            (await pixels()).buffer.asUint8List(),
            before.buffer.asUint8List(),
          ),
          isTrue,
        );
        final redo = b.redo();
        await s.settle();
        await redo;
        expect(
          listEquals(
            (await pixels()).buffer.asUint8List(),
            committed.buffer.asUint8List(),
          ),
          isTrue,
        );
        final cancel = await t.startGesture(_middle + const Offset(-65, -55));
        await cancel.moveBy(const Offset(138, 10));
        for (int i = 0; i < 500 && !s.events.contains('washReady4'); i++) {
          await t.pump(const Duration(milliseconds: 12));
          await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 4)),
          );
        }
        expect(s.events, contains('washReady4'));
        await cancel.cancel();
        await s.settle();
        expect(b.length, 3);
        expect(
          listEquals(
            (await pixels()).buffer.asUint8List(),
            committed.buffer.asUint8List(),
          ),
          isTrue,
        );
        await t.pumpWidget(const SizedBox.shrink());
        return held;
      }

      final crossing = await paint(true), control = await paint(false);
      // The selected red and contact IDs are identical. At x=20 the original
      // blue footprint ends before the sample, so this is transported pigment.
      final sample = (120 * 320 + 180) * 4;
      debugPrint(
        'WASH_TAIL mixed=${crossing.getUint32(sample).toRadixString(16)} control=${control.getUint32(sample).toRadixString(16)}',
      );
      expect(
        crossing.getUint8(sample + 2),
        greaterThan(control.getUint8(sample + 2)),
      );
      expect(crossing.getUint8(sample), lessThan(control.getUint8(sample)));
    },
  );

  testWidgets(
    'far camera stylus pressure, elapsed, world speed, handoff, undo/redo',
    (t) async {
      final b = WorldBook();
      addTearDown(b.dispose);
      final s = _Surface(t, b);
      const origin = Offset(-10000000000, 20000000000);
      await s.mount(center: origin, zoom: 2);
      expect(
        s.state.visibleArea,
        Rect.fromCenter(center: origin, width: 160, height: 120),
      );
      await t.sendEventToBinding(
        const PointerHoverEvent(
          kind: PointerDeviceKind.stylus,
          position: _middle,
        ),
      );
      expect(s.events, isEmpty);
      await t.sendEventToBinding(
        const PointerDownEvent(
          pointer: 83,
          kind: PointerDeviceKind.stylus,
          position: Offset(380, 300),
          pressure: .25,
          tilt: .3,
          orientation: -.7,
          timeStamp: Duration(milliseconds: 100),
        ),
      );
      await t.pump();
      expect(s.events, ['down1', 'guidePaint1']);
      expect(b.length, 0);
      // The next tool and pigment selection do not alter an active gesture.
      await s.mount(wash: true, color: 0xff00ff00, width: 30);
      await t.sendEventToBinding(
        const PointerMoveEvent(
          pointer: 83,
          kind: PointerDeviceKind.stylus,
          buttons: kPrimaryButton,
          position: _middle,
          delta: Offset(20, 0),
          pressureMin: 10,
          pressureMax: 30,
          pressure: 25,
          tilt: .4,
          orientation: .55,
          timeStamp: Duration(milliseconds: 120),
        ),
      );
      await t.sendEventToBinding(
        const PointerUpEvent(
          pointer: 83,
          kind: PointerDeviceKind.stylus,
          position: Offset(420, 300),
          timeStamp: Duration(milliseconds: 140),
        ),
      );
      await s.settle();
      expect(s.errors, isEmpty);
      expect(s.events, ['down1', 'guidePaint1', 'commit1', 'viewPaint1']);
      final mark = s.marks.single;
      expect(mark.take(3), ['line', _color, 16]);
      expect(mark[3], [
        [origin.dx - 10, origin.dy, .25, .3, -.7, 0, 0],
        [origin.dx, origin.dy, .75, .4, .55, 500, 20000],
        [origin.dx + 10, origin.dy, .75, .4, .55, 500, 40000],
      ]);
      expect(await s.centerPixel(), 0x1133ccff);
      await b.undo();
      await s.settle();
      expect(await s.centerPixel(), 0xffffffff);
      await b.redo();
      await s.settle();
      expect(await s.centerPixel(), 0x1133ccff);
    },
  );

  testWidgets(
    'pinch cancels provisional touch, pan/zoom stays focused and writes no ink',
    (t) async {
      final b = WorldBook();
      addTearDown(b.dispose);
      final s = _Surface(t, b);
      await s.mount();
      for (int i = 0; i < 3; i++) {
        final z = s.state.zoom;
        final first = await t.startGesture(const Offset(370, 300), pointer: 10);
        await t.pump();
        final second = await t.startGesture(
          const Offset(430, 300),
          pointer: 11,
        );
        await first.moveTo(const Offset(340, 300));
        await second.moveTo(const Offset(460, 300));
        expect(s.state.zoom, closeTo(z * 2, 1e-8));
        expect(s.state.center.distance, lessThan(1e-8));
        await second.up();
        await first.moveTo(const Offset(320, 300));
        await first.up();
      }
      final pan = await t.startGesture(
        _middle,
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryMouseButton,
      );
      await pan.moveBy(const Offset(-80, 40));
      await pan.up();
      expect(s.state.center.dx, closeTo(10, 1e-8));
      expect(s.state.center.dy, closeTo(-5, 1e-8));
      const local = Offset(188, 156);
      final old = s.state.toWorld(local);
      for (final dy in [-120.0, 120.0, -60.0]) {
        await t.sendEventToBinding(
          PointerScrollEvent(
            position: const Offset(428, 336),
            scrollDelta: Offset(0, dy),
          ),
        );
        expect((s.state.toWorld(local) - old).distance, lessThan(1e-8));
      }
      expect(s.state.zoom, greaterThan(8));
      final finger = await t.startGesture(_middle);
      await finger.cancel();
      await s.settle();
      expect(s.events.where((e) => e.startsWith('cancel')), hasLength(4));
      expect(b.length, 0);
      expect(await s.centerPixel(), 0xffffffff);
      await t.tapAt(_middle);
      await s.settle();
      expect(s.marks.single[3].single.take(2), [
        s.state.center.dx,
        s.state.center.dy,
      ]);
      expect(await s.centerPixel(), 0x1133ccff);
    },
  );

  testWidgets(
    'wash and pen accept consecutive contacts and show native pigment after pen undo',
    (t) async {
      final b = WorldBook();
      addTearDown(b.dispose);
      final s = _Surface(t, b);
      await s.mount(wash: true, width: 36, color: 0xffee4400);
      final wash = await t.startGesture(const Offset(356, 300), pointer: 42);
      await wash.moveBy(
        const Offset(44, 0),
        timeStamp: const Duration(milliseconds: 10),
      );
      await t.pump();
      await wash.moveBy(
        const Offset(44, 0),
        timeStamp: const Duration(milliseconds: 20),
      );
      await wash.up();
      await s.mount();
      await t.tapAt(_middle);
      await s.settle();
      expect(s.errors, isEmpty);
      expect(s.marks.map((e) => e[0]), ['wash', 'line']);
      expect(
        s.events,
        containsAllInOrder([
          'down1',
          'guidePaint1',
          'down2',
          'commit2',
          'viewPaint2',
        ]),
      );
      expect(s.events, containsAllInOrder(['commit1', 'commit2']));
      expect(b.paintBytes, greaterThan(0));
      expect(await s.centerPixel(), 0x1133ccff);
      await b.undo();
      await s.settle();
      final painted = await s.centerPixel();
      expect(painted, isNot(0xffffffff));
      expect(painted, isNot(0x1133ccff));
      await b.redo();
      await s.settle();
      expect(await s.centerPixel(), 0x1133ccff);
      debugPrint(
        'WorldPad debug test host wall us including manual pumps: ${s.times}',
      );
    },
  );

  testWidgets(
    'coalesces camera change while picture is pending and late completion after dispose',
    (t) async {
      final b = _Gate();
      addTearDown(b.dispose);
      final s = _Surface(t, b);
      await s.mount();
      for (int i = 0; i < 20; i++) {
        await t.sendEventToBinding(
          const PointerScrollEvent(
            position: _middle,
            scrollDelta: Offset(0, -10),
          ),
        );
        await t.pump();
      }
      expect(b.regions, hasLength(1));
      b.gate.complete();
      await s.settle();
      expect(b.regions, hasLength(2));
      expect(b.regions.last, s.state.visibleArea);
      final late = _Gate();
      addTearDown(late.dispose);
      await _Surface(t, late).mount();
      await t.pumpWidget(const SizedBox());
      late.gate.complete();
      await t.pump();
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'trackpad keeps anchor under pan, pen ignores simultaneous palm',
    (t) async {
      final b = WorldBook();
      addTearDown(b.dispose);
      final s = _Surface(t, b);
      await s.mount();
      final pad = await t.createGesture(
        kind: PointerDeviceKind.trackpad,
        pointer: 76,
      );
      await pad.panZoomStart(_middle);
      await pad.panZoomUpdate(_middle, pan: const Offset(30, 20), scale: 2);
      await pad.panZoomUpdate(_middle, pan: const Offset(32, 16), scale: 4);
      await pad.panZoomEnd();
      expect(s.state.zoom, 4);
      expect(s.state.center, const Offset(-8, -4));
      expect(s.events, isEmpty);
      final pen = await t.startGesture(
        _middle,
        kind: PointerDeviceKind.stylus,
        pointer: 77,
      );
      final palm = await t.startGesture(const Offset(420, 290), pointer: 78);
      await palm.moveBy(const Offset(50, 40));
      await palm.up();
      await pen.up();
      await s.settle();
      expect(s.state.center, const Offset(-8, -4));
      expect(s.marks.single[3].single.take(2), [-8, -4]);
    },
  );

  testWidgets(
    'oversized wet scratch reports error without partial mark or stuck guide',
    (t) async {
      final b = WorldBook();
      addTearDown(b.dispose);
      final s = _Surface(t, b);
      await s.mount(wash: true, width: 65536);
      await t.tapAt(_middle);
      await s.settle();
      expect(s.errors.single, isA<UnsupportedError>());
      expect(s.events, contains('error1'));
      expect(b.length, 0);
      expect(await s.centerPixel(), 0xffffffff);
      await s.mount(width: 65536);
      await t.tapAt(_middle);
      await s.settle();
      expect(s.marks.single[2], 65536);
      expect(await s.centerPixel(), 0x1133ccff);
    },
  );
}
