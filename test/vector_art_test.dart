import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/main.dart' show DrawingPage;
import 'package:ink_lab/new_drawing_dialog.dart';
import 'package:ink_lab/sketch_store.dart';
import 'package:ink_lab/vector_art.dart';
import 'package:ink_lab/vector_editor.dart';
import 'package:ink_lab/editor_chrome.dart';
import 'package:xml/xml.dart';
import 'package:image/image.dart' as img;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const drawing =
      '<svg viewBox="0 0 24 24"><g stroke="#f00" stroke-width="1" fill="none"><circle cx="12" cy="12" r="8"/><path d="M5 8Q10 1 17 10"/></g><rect x="10" y="10" width="4" height="4" fill="#148ace" rx="1"/></svg>';
  test(
    'SVG imports shapes and curve geometry and exports resolution-independent paths',
    () async {
      final frame = VectorFrame.parse(drawing, fit: const Size(512, 512));
      expect(frame.marks, hasLength(3));
      final saved = frame.svg();
      expect(saved, contains('viewBox="0 0 512.0 512.0"'));
      expect(saved, isNot(contains('<image')));
      expect(VectorFrame.parse(saved).svg(), saved);
      for (final n in [64, 1024]) {
        final data = await renderVector(frame, n, ui.ImageByteFormat.png);
        final image = img.decodePng(data.buffer.asUint8List())!;
        expect(image.width, n);
        expect(image.getPixel(0, 0).a, 0);
        expect(image.getPixel(n ~/ 2, n ~/ 2).b, 206);
      }
      expect(
        () => VectorFrame.parse('<svg><script/></svg>'),
        throwsFormatException,
      );
      expect(
        () => VectorFrame.parse(
          '<svg><image href="https://example.org/a"/></svg>',
        ),
        throwsFormatException,
      );
      expect(
        () => VectorFrame.parse('<svg viewBox="0 0 0 1"/>'),
        throwsFormatException,
      );
    },
  );
  test(
    'poses remain independently editable after saving and reopening',
    () async {
      final dir = Directory.systemTemp.createTempSync('vector');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}/sketch.bin');
      final frame = VectorFrame.parse(drawing, fit: const Size(512, 288));
      final copy = frame.copy();
      copy.marks.first.points.first = const Offset(5, 2);
      expect(frame.svg(), isNot(copy.svg()));
      final sources = [frame.svg(), copy.svg()];
      final doc = await vectorCover(sources, frame);
      expect(doc.read(256, 144), 0xff148ace);
      await SketchStore(file).save(doc);
      final restored = Sketch();
      expect(await SketchStore(file).open(restored), isTrue);
      expect(restored.vectorFrames, sources);
      expect(restored.read(256, 144), doc.read(256, 144));
      final svg = XmlDocument.parse(animatedSvg([frame, copy]));
      expect(svg.findAllElements('animate'), hasLength(2));
    },
  );
  test('stick figure poses interpolate without modifying either keyframe', () {
    const size = Size(320, 320);
    final a = VectorFrame(size, [stickFigure(size, Colors.black, 6)]);
    final b = a.copy();
    final hand = b.marks.single.points.indexOf(const Offset(240, 115));
    b.marks.single.points[hand] = const Offset(166, 115);
    final mid = betweenPoses(a, b, .5);
    expect(mid.marks.single.points[hand], const Offset(203, 115));
    expect(a.marks.single.points[hand], const Offset(240, 115));
    expect(b.marks.single.points[hand], const Offset(166, 115));
    expect(() => betweenPoses(a, VectorFrame(size), .5), throwsFormatException);
  });
  testWidgets('gallery creates a vector project by aspect ratio', (t) async {
    final root = Directory.systemTemp.createTempSync('vector-dialog');
    addTearDown(() => root.deleteSync(recursive: true));
    NewDrawing? result;
    await t.pumpWidget(
      MaterialApp(
        theme: tipStrokeTheme(),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showNewDrawingDialog(
                context,
                root,
                fromVector: (value) async {
                  result = value;
                },
              ),
              child: const Text('New'),
            ),
          ),
        ),
      ),
    );
    Future<void> tap(String text) async {
      await t.tap(find.text(text).last);
      await t.pumpAndSettle();
    }

    await tap('New');
    for (
      int i = 0;
      i < 10 && find.text("Single canvas").evaluate().isEmpty;
      i++
    ) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 80)),
      );
    }
    await t.pumpAndSettle();
    await tap('Single canvas');
    await tap('Vector · SVG');
    await tap('Square · 1:1');
    await tap('Portrait · 9:16');
    await tap('Create');
    expect(result!.width / result!.height, 9 / 16);
    expect(result!.layout, isNull);
  });
  testWidgets('draw, edit, duplicate pose and undo', (t) async {
    final dir = Directory.systemTemp.createTempSync('vector-ui');
    addTearDown(() => dir.deleteSync(recursive: true));
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(360, 720);
    addTearDown(t.view.reset);
    final doc = Sketch(width: 512, height: 512)
      ..vectorFrames = [VectorFrame(const Size(512, 512)).svg()];
    final file = File('${dir.path}/sketch.bin');
    await t.runAsync(() => SketchStore(file).save(doc));
    await t.pumpWidget(
      MaterialApp(
        theme: tipStrokeTheme(),
        home: DrawingPage(
          sketchFile: file,
          brushDirectory: dir,
          title: 'Vector',
        ),
      ),
    );
    final sheet = find.byKey(const ValueKey('drawing-surface'));
    for (int i = 0; i < 100 && sheet.evaluate().isEmpty; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 15)),
      );
      await t.pump();
    }
    expect(sheet, findsOneWidget);
    expect(find.byType(CanvasHeader), findsOneWidget);
    expect(find.byType(InteractiveViewer), findsNothing);
    Future<void> tap(String label) async {
      await t.tap(find.byTooltip(label));
      await t.pump();
    }

    await tap('Ellipse');
    await t.dragFrom(
      t.getCenter(sheet) - const Offset(85, 85),
      const Offset(170, 170),
    );
    await t.pump();
    await tap('Select and edit points');
    await t.tapAt(t.getCenter(sheet) + const Offset(85, 0));
    await t.pump();
    expect(find.byTooltip('Delete shape'), findsOneWidget);
    await tap('Duplicate pose');
    expect(find.text('2 / 2'), findsOneWidget);
    await tap('Undo');
    expect(find.text('1 / 1'), findsOneWidget);
    await tap('Redo');
    expect(find.text('2 / 2'), findsOneWidget);
    await tap('Pan and zoom');
    await t.dragFrom(t.getCenter(sheet), const Offset(32, 0));
    await t.pump();
    await tap('Select and edit points');
    await t.tapAt(t.getCenter(sheet) + const Offset(117, 0));
    await t.pump();
    expect(find.byTooltip('Delete shape'), findsOneWidget);
    await t.pumpWidget(const SizedBox.shrink());
  });
}
