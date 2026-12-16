import 'dart:convert';
import 'dart:io';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:ink_lab/canvas_resize.dart';
import 'package:ink_lab/canvas_resize_panel.dart';
import 'package:ink_lab/native_import.dart';
import 'package:ink_lab/sketch.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'non-aligned edge shifts retain the active and offscreen cel, clip on every side, and undo once',
    () {
      final s = Sketch(width: 260, height: 150)
        ..tool = DrawingTool.pen
        ..nib = InkNib.direct
        ..size = 3;
      void dot(int x, int y, int color) {
        s.color = color;
        s.start(Offset(x + .5, y + .5), 1, 0, 0);
        s.finish();
      }

      dot(127, 120, 0xff123456);
      dot(250, 10, 0xffabcdef);
      s.addFrame();
      dot(130, 127, 0xff56789a);
      s.selection = const Rect.fromLTWH(126, 118, 18, 18);
      final before = s.encode(), history = s.undoCount;
      expect(s.resizeCanvas(190, 150, offsetX: 9, offsetY: -7), isTrue);
      expect(s.selection, isNull);
      expect(s.undoCount, history + 1);
      expect(s.read(139, 120), 0xff56789a);
      s.selectFrame(0);
      expect(s.read(136, 113), 0xff123456);
      expect(s.read(189, 3), 0);
      s.selectFrame(1);
      s.undo();
      expect(s.encode(), before);
      s.redo();
      expect(s.read(139, 120), 0xff56789a);
    },
  );
  test(
    'a photo extending past an original edge is visible after expansion and its source survives undo',
    () async {
      final d = Directory.systemTemp.createTempSync('resize-photo');
      addTearDown(() => d.deleteSync(recursive: true));
      final assets = await Directory('${d.path}/assets').create();
      final image = img.Image(width: 32, height: 32, numChannels: 4)
        ..clear(img.ColorRgba8(0, 0, 255, 255));
      final original = img.encodePng(image);
      await File('${assets.path}/img.source').writeAsBytes(original);
      await File('${d.path}/manifest.json').writeAsString(
        jsonEncode({
          'schemaVersion': 12,
          'widthPx': 64,
          'heightPx': 64,
          'name': 'Resize',
          'selectedLayerId': 'img',
          'layers': [
            {
              'id': 'img',
              'kind': 'image',
              'name': 'Photo',
              'originalWidthPx': 32,
              'originalHeightPx': 32,
              'centerX': 0,
              'centerY': 16,
              'scale': 1,
              'filtered': false,
            },
          ],
        }),
      );
      final s = (await importNativeDrawing(d)).sketch;
      final prev = s.layerPhoto(0)!;
      expect(await s.resizeArtwork(96, 64, offsetX: 32), isTrue);
      expect(s.layerPhoto(0)!.x, 32);
      expect(s.layerPhoto(0)!.original, same(prev.original));
      expect(s.read(20, 12), 0xff0000ff);
      s.undo();
      expect(s.layerPhoto(0)!.x, 0);
      expect(s.width, 64);
      s.redo();
      expect(s.read(20, 12), 0xff0000ff);
    },
  );
  test(
    'edge drags clamp the resulting width and height as in native canvas bounds',
    () {
      const e = CanvasEdges.zero;
      final a = e.dragged(-1, -1, 200, 20, 100, 50);
      expect((a.left, a.top, a.width(100), a.height(50)), (-84, -20, 16, 30));
      expect(a.dragged(1, 0, 10000, 0, 100, 50).width(100), 8192);
    },
  );
  testWidgets(
    'numeric preview cancels cleanly then applies arbitrary dimensions',
    (tester) async {
      final s = Sketch(width: 200, height: 100);
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => showCanvasResize(context, s),
                child: const Text('Resize'),
              ),
            ),
          ),
        ),
      );
      Future<void> edit() async {
        await tester.tap(find.text('Resize'));
        await tester.pumpAndSettle();
        await tester.enterText(find.widgetWithText(TextField, 'Left'), '7');
        await tester.pump();
      }

      await edit();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(s.width, 200);
      await edit();
      await tester.tap(find.text('Apply'));
      await tester.pumpAndSettle();
      expect(s.width, 207);
      expect(s.height, 100);
    },
  );
}
