import 'support/windows_scratch.dart';
import 'dart:async';
import 'dart:io' show Directory, FileSystemException;
import 'dart:convert';
import 'dart:ui' as ui;
import 'dart:typed_data';

import 'package:flutter/gestures.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/brush_catalog.dart';
import 'package:ink_lab/brush_preferences.dart';
import 'package:ink_lab/ink_mode.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/world/paint_patch.dart';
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
    LibraryBrush? brush,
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
                  brush: brush,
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

// Hold the *real* ordered commit at a deterministic boundary. Even on
// a very fast host the second stroke must see the first before it is saved.
class _SavingBook extends WorldBook {
  final release = Completer<void>();
  final received = <WorldStroke>[];
  bool rejectFirst = false;

  @override
  Future<void> wash(
    WorldStroke command, {
    AdaptiveWindow? window,
    WetHandoff? handoff,
  }) async {
    received.add(command);
    await release.future;
    if (rejectFirst && command == received.first) {
      throw const FileSystemException('Fixture write failure');
    }
    return super.wash(command, window: window, handoff: handoff);
  }
}

Future<void> _ready(_Surface s) async {
  for (int i = 0; i < 500; i++) {
    await s.tester.pump(const Duration(milliseconds: 12));
    if (s.state.liveWashReady) return;
    await s.tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 4)),
    );
  }
  fail('No live pigment while held: ${s.events} ${s.errors}');
}

Future<Uint8List> _pixels(_Surface s) async {
  final boundary =
      s.shot.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  return (await s.tester.runAsync(() async {
    final image = await boundary.toImage();
    try {
      return Uint8List.sublistView(
        (await image.toByteData(format: ui.ImageByteFormat.rawStraightRgba))!,
      );
    } finally {
      image.dispose();
    }
  }))!;
}

Future<TestGesture> _crossDuringSave(_Surface s) async {
  final t = s.tester;
  await s.mount(wash: true, width: 86, color: 0xff001cff);
  await s.settle();
  final blue = await t.startGesture(_middle + const Offset(-28, -65));
  await blue.moveBy(
    const Offset(0, 130),
    timeStamp: const Duration(milliseconds: 100),
  );
  await blue.up();
  await s.mount(wash: true, width: 46, color: 0xffff1800);
  final red = await t.startGesture(
    _middle + const Offset(-77, 0),
    kind: PointerDeviceKind.stylus,
  );
  await red.moveBy(
    const Offset(78, 0),
    timeStamp: const Duration(milliseconds: 40),
  );
  await _ready(s);
  expect(s.events, contains('washReady2'));
  final mid = await _pixels(s);
  await red.moveBy(
    const Offset(111, 0),
    timeStamp: const Duration(milliseconds: 90),
  );
  await _ready(s);
  final held = await _pixels(s);
  expect(
    held[(120 * 320 + 246) * 4 + 1],
    lessThan(mid[(120 * 320 + 246) * 4 + 1]),
  );
  expect(s.state.drawing, isTrue);
  expect(s.book.length, 0);
  return red;
}

void main() {
  testWidgets(
    '65536 pen covers exposed frame beyond sixfold surround and fits after pan',
    (t) async {
      final dir = Directory.systemTemp.createTempSync('huge-fit-');
      final book = (await t.runAsync(
        () => WorldBook.open(dir, adaptive: true),
      ))!;
      addTearDown(() async {
        if (!book.isClosed) await book.close();
        await removeWindowsScratch(dir);
      });
      final s = _Surface(t, book);
      await s.mount(width: 65536, center: const Offset(-80000, 30000));
      await s.settle();
      await t.tapAt(_middle);
      await s.settle();
      for (int i = 0; i < 150 && s.state.edgeBytes == 0; i++) {
        await t.pump(const Duration(milliseconds: 16));
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 4)),
        );
      }
      final a = await t.startGesture(_middle - const Offset(120, 0));
      final b = await t.startGesture(_middle + const Offset(120, 0));
      await a.moveTo(_middle - const Offset(6, 0));
      await b.moveTo(_middle + const Offset(6, 0));
      await t.pump();
      final rgba = await _pixels(s);
      expect(rgba[(320 * 120 + 10) * 4], 17);
      await a.up(timeStamp: const Duration(milliseconds: 90));
      await b.up(timeStamp: const Duration(milliseconds: 92));
      await s.settle();
      expect(s.state.zoom, closeTo(.05, 1e-6)); // No recent contraction.
      expect((await _pixels(s))[(320 * 120 + 10) * 4], 17);
      final c = await t.startGesture(_middle - const Offset(120, 0));
      final d = await t.startGesture(_middle + const Offset(120, 0));
      await c.moveTo(
        _middle - const Offset(30, 0),
        timeStamp: const Duration(milliseconds: 60),
      );
      await d.moveTo(
        _middle + const Offset(30, 0),
        timeStamp: const Duration(milliseconds: 80),
      );
      await d.up(timeStamp: const Duration(milliseconds: 90));
      await c.up(timeStamp: const Duration(milliseconds: 95));
      await s.settle();
      expect(s.state.visibleArea.width, greaterThan(65536));
      final fitZoom = s.state.zoom;
      s.state.resetView();
      await s.settle();
      expect(
        s.state.visibleArea.contains(const Offset(-112768, 30000)),
        isTrue,
      );
      expect(s.state.visibleArea.contains(const Offset(-47232, 30000)), isTrue);
      await t.runAsync(book.undo);
      await s.settle();
      s.state.resetView();
      expect(s.state.zoom, 1);
      await t.runAsync(book.redo);
      await s.settle();
      s.state.resetView();
      await s.settle();
      expect(s.state.center.dx, closeTo(-80000, 0.1));
      expect(s.state.zoom, fitZoom);
      final pan = await t.startGesture(
        _middle,
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryMouseButton,
      );
      await pan.moveBy(const Offset(500, 0));
      await pan.up();
      await s.settle();
      expect(await s.centerPixel(), 0xffffffff);
      final cover = await t.runAsync(() async {
        final codec = await ui.instantiateImageCodec(
          (await s.state.thumbnail())!,
        );
        final im = (await codec.getNextFrame()).image;
        final data = await im.toByteData();
        im.dispose();
        codec.dispose();
        return data!;
      });
      expect(cover!.getUint8((120 * 240 + 120) * 4), 17);
      expect(cover.getUint8(0), 255);
      await t.pumpWidget(const SizedBox());
    },
  );

  for (final alpha in [255, 128]) {
    testWidgets('Round pen 101 held and placed, dense overlap alpha $alpha', (
      t,
    ) async {
      final dir = Directory.systemTemp.createTempSync('round-pad-');
      final book = (await t.runAsync(
        () => WorldBook.open(dir, adaptive: true),
      ))!;
      addTearDown(() async {
        if (!book.isClosed) await book.close();
        await removeWindowsScratch(dir);
      });
      final s = _Surface(t, book);
      await s.mount(
        width: 101,
        zoom: 3.125,
        center: const Offset(.375, -.125),
        color: alpha << 24,
      );
      await s.settle();
      final g = await t.startGesture(
        _middle,
        kind: alpha == 255 ? PointerDeviceKind.touch : PointerDeviceKind.mouse,
      );
      for (int i = 0; i < 260; i++) {
        await g.moveTo(_middle + Offset(i.isEven ? 13 : -13, i % 5.0));
      }
      await t.pump();
      final held = await s.centerPixel();
      await g.up();
      await s.settle();
      final placed = await s.centerPixel();
      // Direct group compositing over paper can round by one channel step
      // compared with placing the transparent tile on white afterwards.
      expect(held >> 24, closeTo(255 - alpha, alpha == 255 ? 0 : 1));
      expect(placed >> 24, 255 - alpha);
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder)
        ..clipRect(const Rect.fromLTWH(0, 0, 320, 240));
      final points = <RevealPoint>[
        for (int i = 0; i < 260; i++)
          (
            point: Offset(160 + i % 3.0, 120),
            pressure: 1.0,
            tilt: 0.0,
            direction: 0.0,
            speed: 0.0,
            micros: i,
          ),
      ];
      drawRoundPen(canvas, Offset.zero, 1, points, 101, alpha << 24);
      final picture = recorder.endRecording();
      final data = await t.runAsync(() async {
        final image = await picture.toImage(320, 240);
        final bytes = await image.toByteData();
        image.dispose();
        return bytes!;
      });
      picture.dispose();
      expect(data!.getUint8(4 * (120 * 320 + 160) + 3), alpha);
      expect(data.getUint8(4 * (120 * 320 + 100) + 3), 0);
      await t.runAsync(book.undo);
      await s.settle();
      expect(await s.centerPixel(), 0xffffffff);
      await t.runAsync(book.redo);
      await s.settle();
      expect(await s.centerPixel(), placed);
      // Redo schedules a zero-delay surround read outside book.settled.
      // Keep pumping its fake-async zone until the read and upload finish.
      for (var i = 0; i < 300 && s.state.edgeBytes == 0; ++i) {
        await t.pump(const Duration(milliseconds: 16));
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 4)));
      }
      expect(s.state.edgeBytes, greaterThan(0));
      await t.pumpWidget(const SizedBox());
      await t.runAsync(book.close);
      expect(book.isClosed, isTrue);
    });
  }
  testWidgets(
    'a live dry mask survives a tool switch and places without a round substitute',
    (t) async {
      final dir = Directory.systemTemp.createTempSync('live-dry-');
      final book = (await t.runAsync(
        () => WorldBook.open(dir, adaptive: true),
      ))!;
      addTearDown(() async {
        if (!book.isClosed) book.dispose();
        await removeWindowsScratch(dir);
      });
      final tips = (await t.runAsync(() => BrushPreferences.load(dir)))!;
      final brush = tips.brushes.singleWhere(
        (b) => b.id == 'experimental-dry-rake-v1',
      );
      final s = _Surface(t, book);
      await s.mount(wash: true, brush: brush, width: 54);
      await s.settle();
      final blank = await _pixels(s);
      final g = await t.startGesture(
        _middle - const Offset(72, 0),
        kind: PointerDeviceKind.stylus,
      );
      await g.moveTo(_middle + const Offset(72, 0));
      await _ready(s);
      await t.pump();
      final held = await _pixels(s);
      expect(listEquals(blank, held), isFalse);
      expect(book.length, 0);
      await s.mount(wash: true, width: 12);
      await g.up();
      await s.settle();
      final placed = await _pixels(s);
      expect(book.length, 1);
      expect(s.errors, isEmpty);
      expect(listEquals(held, placed), isTrue);
      await t.runAsync(book.undo);
      await s.settle();
      expect(listEquals(blank, await _pixels(s)), isTrue);
      await t.runAsync(book.redo);
      await s.settle();
      expect(listEquals(placed, await _pixels(s)), isTrue);
    },
  );

  testWidgets(
    'pinching exposes saved Adaptive edges on the first frame, then refines without double paint',
    (t) async {
      final folder = Directory.systemTemp.createTempSync('tipstroke-pinch-');
      final book = (await t.runAsync(
        () => WorldBook.open(folder, adaptive: true),
      ))!;
      addTearDown(() async {
        if (!book.isClosed) await book.close();
        await folder.delete(recursive: true);
      });
      final s = _Surface(t, book);
      await s.mount(wash: true, width: 65536);
      await s.settle();
      final blue = await t.startGesture(
        _middle,
        kind: PointerDeviceKind.stylus,
      );
      await blue.moveBy(const Offset(15, 18));
      await blue.up();
      await s.settle();

      // This red vector is initially entirely outside the camera.
      await t.runAsync(
        () => book.pen(
          [
            for (final y in [-120.0, 120.0])
              (
                point: Offset(330, y),
                pressure: 1.0,
                tilt: 0.0,
                direction: 0.0,
                speed: 0.0,
                micros: y < 0 ? 0 : 2000,
              ),
          ],
          color: 0xffdc2911,
          width: 60,
        ),
      );
      await s.settle();
      for (int i = 0; i < 300 && s.state.edgeBytes == 0; i++) {
        await t.pump(const Duration(milliseconds: 16));
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 3)),
        );
      }
      expect(s.state.edgeBytes, inInclusiveRange(1, 2 * 384 * 384 * 4));
      final a = await t.startGesture(_middle - const Offset(120, 0));
      final b = await t.startGesture(_middle + const Offset(120, 0));
      await a.moveTo(_middle - const Offset(30, 0));
      await b.moveTo(_middle + const Offset(30, 0));
      await t.pump();
      expect(s.state.zoom, closeTo(.25, 1e-8));
      expect(s.state.refreshing, isTrue);
      expect(s.events, contains('edgePaint0'));
      expect(s.events, contains('edgePaint1'));
      expect(await s.state.thumbnail(), isNull);
      final held = await _pixels(s);
      int channel(Uint8List rgba, int x, int c) =>
          rgba[(320 * 120 + x) * 4 + c];
      void check(Uint8List rgba) {
        expect(channel(rgba, 242, 0), greaterThan(channel(rgba, 242, 2) + 100));
        for (final x in [5, 53, 119, 120, 159, 199, 200, 306]) {
          expect(channel(rgba, x, 2), greaterThan(channel(rgba, x, 0) + 4));
        }
      }

      check(held);
      await b.up();
      await a.up();
      await s.settle();
      final placed = await _pixels(s);
      check(placed);
      for (final x in [119, 120, 159, 199, 200]) {
        expect(channel(held, x, 0), closeTo(channel(placed, x, 0), 3));
      }
      expect(book.length, 2);
      await t.runAsync(() => book.undo());
      expect(s.state.edgeBytes, 0);
      await s.settle();
      final undone = await _pixels(s);
      expect(channel(undone, 242, 2), greaterThan(channel(undone, 242, 0)));
      await t.runAsync(() => book.redo());
      await s.settle();
      expect(listEquals(await _pixels(s), placed), isTrue);

      // Supersede an idle fetch with a pan far beyond both the finite wash
      // and the cached surround. Never stretch the last sample into paper.
      await t.pump(const Duration(milliseconds: 95));
      final pan = await t.startGesture(
        _middle,
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryMouseButton,
      );
      await pan.moveBy(const Offset(64000, 0));
      await t.pump();
      await pan.cancel();
      await s.settle();
      expect(await s.centerPixel(), 0xffffffff);
      expect(book.length, 2);
      s.state.resetView();
      await s.settle();
      expect((await s.centerPixel()) & 0xff, 255);
      expect(await s.centerPixel(), isNot(0xffffffff));
      expect(s.errors, isEmpty);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'a huge live Adaptive wash keeps a fine stripe visible before lift',
    (t) async {
      final folder = Directory.systemTemp.createTempSync('overscreen-wash-');
      final book = (await t.runAsync(
        () => WorldBook.open(folder, adaptive: true),
      ))!;
      addTearDown(() async {
        if (!book.isClosed) book.dispose();
        await folder.delete(recursive: true);
      });
      final s = _Surface(t, book);
      await s.mount(wash: true, width: 64);
      await s.settle();
      final blue = await t.startGesture(
        _middle - const Offset(0, 80),
        kind: PointerDeviceKind.stylus,
      );
      await blue.moveTo(_middle + const Offset(0, 80));
      await _ready(s);
      await blue.up();
      await s.settle();
      final background = await _pixels(s);
      await s.mount(wash: true, width: 65536, color: 0xffdf2b14);
      final red = await t.startGesture(
        _middle - const Offset(120, 0),
        kind: PointerDeviceKind.stylus,
      );
      await red.moveTo(_middle + const Offset(120, 0));
      await _ready(s);
      await t.pump();
      final held = await _pixels(s);
      expect(book.length, 1);
      expect(s.state.drawing, isTrue);
      await red.up();
      await s.settle();
      expect(book.length, 2);
      final placed = await _pixels(s);
      int stayedBlue = 0, redOnPaper = 0, jumped = 0;
      for (int i = 0; i < held.length; i += 4) {
        if (background[i + 2] - background[i] > 24 && held[i + 2] - held[i] > 4)
          stayedBlue++;
        if (background[i + 1] == 255 && held[i] - held[i + 1] > 6) redOnPaper++;
        if ((held[i] - placed[i]).abs() > 10 ||
            (held[i + 2] - placed[i + 2]).abs() > 10)
          jumped++;
      }
      expect(stayedBlue, greaterThan(100));
      expect(redOnPaper, greaterThan(2000));
      expect(jumped, lessThan(30));
      expect(s.errors, isEmpty);
      await t.pumpWidget(const SizedBox());
      // The writer completed in the test clock zone. Let filesystem callbacks
      // and the fake clock both run until the writer lock has been released.
      var released = false;
      final closing = book.close().whenComplete(() => released = true);
      for (int i = 0; !released && i < 500; i++) {
        await t.pump(const Duration(milliseconds: 12));
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 4)),
        );
      }
      expect(released, isTrue);
      await closing;
    },
  );

  testWidgets(
    'Back-to-back wash uses prior uncommitted pigment and matches Pixel after lift',
    (t) async {
      final b = _SavingBook();
      addTearDown(b.dispose);
      final s = _Surface(t, b);
      final red = await _crossDuringSave(s);
      final held = await _pixels(s);
      await red.up();
      await t.pump();
      expect(b.received, hasLength(2));
      expect(b.length, 0);
      b.release.complete();
      await s.settle();
      expect(b.length, 2);
      expect(s.errors, isEmpty);
      final placed = await _pixels(s);
      var peak = 0;
      for (int i = 0; i < held.length; i++) {
        final diff = (placed[i] - held[i]).abs();
        if (diff > peak) peak = diff;
      }
      expect(peak, lessThanOrEqualTo(2));

      // Match the exact engine samples after any tool-side filtering.
      final doc = Sketch(width: 512, height: 512)
        ..inkMode = InkMode.baseline
        ..tool = DrawingTool.pen;
      doc.tips.useScreenSize = false;
      for (final stroke in b.received) {
        doc
          ..libraryBrush = stroke.brush
          ..size = stroke.width
          ..tipOpacity = stroke.opacity
          ..color = stroke.color;
        for (final (index, p) in stroke.samples.indexed) {
          doc.strokeSpeed = p.speed;
          final at = p.point + const Offset(256, 256);
          if (index == 0) {
            doc.start(
              at,
              p.pressure,
              p.tilt,
              p.direction,
              colorSeed: stroke.seed,
            );
          } else {
            doc.extend(at, p.pressure, p.tilt, p.direction);
          }
        }
        doc.finish();
      }
      int differences = 0;
      for (int y = -120; y < 120; y++) {
        for (int x = -160; x < 160; x++) {
          if (doc.layerPixel(0, x + 256, y + 256) != b.nativePixel(x, y))
            differences++;
        }
      }
      debugPrint(
        'QUEUED_WASH heldToFinalPeak=$peak PixelARGBDifferences=$differences',
      );
      expect(differences, 0);
      final undo = b.undo();
      await s.settle();
      await undo;
      expect(b.length, 1);
      expect(b.nativePixel(86, 0), 0);
      final redo = b.redo();
      await s.settle();
      await redo;
      expect(listEquals(await _pixels(s), placed), isTrue);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );

  for (final failFirst in [false, true]) {
    testWidgets('Two lifts before any frame, failed first = $failFirst', (
      t,
    ) async {
      final b = _SavingBook()..rejectFirst = failFirst;
      addTearDown(b.dispose);
      final s = _Surface(t, b);
      await s.mount(wash: true, width: 48);
      await s.settle();
      for (final x in [-65.0, 65.0]) {
        final pen = await t.startGesture(
          _middle + Offset(x, -30),
          kind: PointerDeviceKind.stylus,
        );
        await pen.moveBy(
          const Offset(0, 60),
          timeStamp: const Duration(milliseconds: 80),
        );
        await pen.up();
      }
      expect(s.state.drawing, isFalse);
      expect(b.received, hasLength(2));
      for (int i = 0; i < 500 && !s.events.contains('washReady2'); i++) {
        await t.pump(const Duration(milliseconds: 12));
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 4)),
        );
      }
      expect(s.events, contains('washReady2'));
      expect(b.length, 0);
      final pending = await _pixels(s);
      b.release.complete();
      await s.settle();
      expect(b.length, failFirst ? 1 : 2);
      expect(s.errors, hasLength(failFirst ? 1 : 0));
      expect(b.nativePixel(-65, 0) != 0, !failFirst);
      expect(b.nativePixel(65, 0), isNot(0));
      expect(listEquals(await _pixels(s), pending), !failFirst);
      await t.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('Cancelled successor leaves the still-saving wash untouched', (
    t,
  ) async {
    final b = _SavingBook();
    addTearDown(b.dispose);
    final s = _Surface(t, b);
    final red = await _crossDuringSave(s);
    await red.cancel();
    b.release.complete();
    await s.settle();
    expect(b.received, hasLength(1));
    expect(b.length, 1);
    expect(b.nativePixel(-28, 0) >>> 24, greaterThan(0));
    expect(b.nativePixel(86, 0), 0);
    expect(s.errors, isEmpty);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'Failed predecessor restarts the held preview on unmodified pigment',
    (t) async {
      final b = _SavingBook()..rejectFirst = true;
      addTearDown(b.dispose);
      final s = _Surface(t, b);
      final red = await _crossDuringSave(s);
      final before = await _pixels(s);
      b.release.complete();
      await t.pump();
      await _ready(s);
      expect(s.errors.single, isA<FileSystemException>());
      expect(s.state.drawing, isTrue);
      final corrected = await _pixels(s);
      final tail = (120 * 320 + 180) * 4;
      expect(before[tail], lessThan(corrected[tail]));
      expect(before[tail + 2], greaterThan(corrected[tail + 2]));
      await red.up();
      await s.settle();
      expect(b.length, 1);
      expect(listEquals(await _pixels(s), corrected), isTrue);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );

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
