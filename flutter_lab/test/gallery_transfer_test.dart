import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/artwork_export.dart';
import 'package:ink_lab/export_destination.dart';
import 'package:ink_lab/gallery_page.dart';
import 'package:ink_lab/gallery_store.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/sketch_store.dart';

void main() {
  testWidgets(
    'Files export reopens in a fresh gallery after a provider renames the attachment',
    (t) async {
      final support = Directory.systemTemp.createTempSync('receiver-');
      addTearDown(() => support.delete(recursive: true));
      const media = MethodChannel('dev.tipstroke/media');
      const incoming = MethodChannel('dev.tipstroke/incoming-projects');
      final messenger = t.binding.defaultBinaryMessenger;
      final attachment = File('${support.path}/document.bin');
      messenger.setMockMethodCallHandler(media, (call) async {
        expect(call.method, 'saveFileFromPath');
        expect(call.arguments['name'], endsWith('.tipstroke'));
        final output = File(call.arguments['path']);
        await output.copy(attachment.path);
        final fixture = Platform.environment['TIPSTROKE_ATTACHMENT_FIXTURE'];
        if (fixture != null) await output.copy(fixture);
        return true;
      });
      messenger.setMockMethodCallHandler(incoming, (call) async {
        expect(call.method, 'take');
        return attachment.path;
      });
      await t.pumpWidget(const MaterialApp(home: SizedBox()));
      final context = t.element(find.byType(SizedBox).first);
      await t.runAsync(() async {
        final doc = Sketch(width: 48, height: 32)
          ..tool = DrawingTool.pen
          ..nib = InkNib.direct
          ..size = 8
          ..color = 0xff102080
          ..start(const Offset(12, 12), 1, 0, 0)
          ..finish()
          ..addLayer()
          ..color = 0xff408010
          ..start(const Offset(28, 12), 1, 0, 0)
          ..finish();
        expect(
          await deliverEditableProjects(
            context,
            ExportDestination.files,
            'Café',
            [(name: 'Café', drawing: doc.snapshotForDisk())],
          ),
          isTrue,
        );
      });
      GalleryProject? opened;
      await t.pumpWidget(
        MaterialApp(
          home: GalleryPage(
            supportDirectory: support,
            incomingProjects: incoming,
            editor: (p) {
              opened = p;
              return const SizedBox();
            },
          ),
        ),
      );
      for (var i = 0; i < 300 && opened == null; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 15)),
        );
        await t.pump(const Duration(milliseconds: 30));
      }
      expect(
        opened?.name,
        'Café',
        reason: t
            .widgetList<Text>(find.byType(Text))
            .map((w) => w.data)
            .join(' '),
      );
      await t.runAsync(() async {
        expect(await attachment.exists(), isFalse);
        final doc = Sketch();
        final store = SketchStore(opened!.sketchFile);
        await store.open(doc);
        expect([doc.width, doc.height], [48, 32]);
        expect(doc.layerPixel(0, 12, 12), 0xff102080);
        expect(doc.layerPixel(1, 28, 12), 0xff408010);
        doc.addLayer();
        await store.save(doc);
        final reopened = Sketch();
        await SketchStore(opened!.sketchFile).open(reopened);
        expect(reopened.layerCount, 3);
      });
      await t.pumpWidget(const SizedBox());
    },
  );
}
