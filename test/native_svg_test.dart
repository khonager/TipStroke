import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:archive/archive_io.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/native_import.dart';
import 'package:ink_lab/native_package.dart';
import 'package:ink_lab/native_package_picker.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/vector_source.dart';

const _art =
    '<svg viewBox="0 0 48 32">'
    '<rect x="3" y="4" width="23" height="24" fill="#cd4b72"/>'
    '<path d="M6 9 C14 26 22 3 41 17" stroke="#0d0228" stroke-width="2" fill="none"/>'
    '</svg>';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory temp;
  setUp(
    () async => temp = await Directory.systemTemp.createTemp('native-vectors-'),
  );
  tearDown(() => temp.delete(recursive: true));

  for (final animated in [false, true]) {
    test(
      'exchange keeps independent paint and SVG paths (animation $animated)',
      () async {
        final doc = Sketch(width: 48, height: 32)
          ..tool = DrawingTool.pen
          ..nib = InkNib.direct
          ..size = 7
          ..color = 0xff18af71;
        doc.start(const Offset(12, 12), 1, 0, 0);
        doc.finish();
        if (animated) {
          doc.addFrame();
          doc.start(const Offset(38, 26), 1, 0, 0);
          doc.finish();
        }
        expect(await doc.importSvg(_art, name: 'Logo'), isTrue);
        doc.setLayerBlendMode(1, LayerBlendMode.multiply);
        doc.setLayerOpacity(1, .75);
        doc.setLayerLocked(1, true);
        final svg = doc.vectorSource(1)!.metadata;
        final id = doc.layerId(1);
        final file = File('${temp.path}/Sketch Ü.tipstroke');
        writeNativePackages(file, [
          (name: 'Screen', drawing: doc.snapshotForDisk()),
        ]);
        final archive = ZipDecoder().decodeBytes(await file.readAsBytes());
        ArchiveFile find(String suffix) =>
            archive.files.singleWhere((f) => f.name.endsWith(suffix));
        final manifest = jsonDecode(
          utf8.decode(find('/manifest.json').content),
        );
        expect(manifest.containsKey('animation'), animated);
        expect(manifest['layers'][1]['kind'], 'raster');
        expect(utf8.decode(find('/layers/$id/artwork.svg').content), svg);
        expect(find('/layers/$id/tiles/0_0.png').size, greaterThan(0));
        final opened = (await openNativePackage(file)).single.sketch;
        expect(opened.activeLayer, 1);
        expect(opened.layerId(1), id);
        expect(opened.layerName(1), 'Logo');
        expect(opened.layerBlendMode(1), LayerBlendMode.multiply);
        expect(opened.layerOpacity(1), .75);
        expect(opened.isUserLocked(1), isTrue);
        expect(opened.isTimelineBackground(1), isTrue);
        expect(opened.vectorSource(0), isNull);
        expect(opened.vectorSource(1)!.metadata, svg);
        expect(
          opened.vectorSource(1)!.frame().marks.last.commands,
          contains('C'),
        );
        expect(opened.frameCount, doc.frameCount);
        expect(opened.canUndo, isFalse);
        for (var frame = 0; frame < doc.frameCount; frame++) {
          doc.selectFrame(frame);
          opened.selectFrame(frame);
          expect(opened.compositeTile(0), orderedEquals(doc.compositeTile(0)!));
        }
        opened.setLayerLocked(1, false);
        expect(opened.layerCapabilities(1).canEditPaths, isTrue);
      },
    );
  }

  test(
    'broken, oversized and conflicting SVG attachments fail closed',
    () async {
      final layer = <String, dynamic>{
        'id': 'logo',
        'name': 'Ink',
        'kind': 'raster',
        'vectorAttachment': true,
      };
      final data = <String, dynamic>{
        'schemaVersion': 14,
        'widthPx': 48,
        'heightPx': 32,
        'name': 'Demo',
        'layers': [layer],
      };
      final manifest = File('${temp.path}/manifest.json');
      final file = File('${temp.path}/layers/logo/artwork.svg');
      await file.parent.create(recursive: true);
      Future<void> reject() async {
        await manifest.writeAsString(jsonEncode(data));
        await expectLater(importNativeDrawing(temp), throwsFormatException);
      }

      await reject();
      await file.writeAsString('<svg><script/></svg>');
      await reject();
      final h = await file.open(mode: FileMode.write);
      try {
        await h.truncate(VectorSource.maxLength + 1);
      } finally {
        await h.close();
      }
      await reject();
      await file.writeAsString(
        VectorSource.importSvg(_art, const Size(48, 32)).metadata,
      );
      layer['vectorAttachment'] = '../elsewhere.svg';
      await reject();
      layer['vectorAttachment'] = true;
      layer['kind'] = 'image';
      await reject();
      layer['kind'] = 'raster';
      layer['linkedColor'] = 0xff010203;
      await reject();
      layer.remove('linkedColor');
      // A compatibility reader needs PNGs. Our own reader must render the
      // validated source even if those derived files are missing or stale.
      await manifest.writeAsString(jsonEncode(data));
      final fromPaths = (await importNativeDrawing(temp)).sketch;
      final reference = Sketch(width: 48, height: 32);
      await reference.importSvg(_art);
      expect(
        fromPaths.compositeTile(0),
        orderedEquals(reference.compositeTile(0)!),
      );
      final animation = <String, dynamic>{
        'frames': [
          {'id': 'a'},
        ],
      };
      data['animation'] = animation;
      await reject();
      animation['backgroundLayerIds'] = ['logo'];
      animation['imageCels'] = [
        {'layerId': 'logo', 'frames': []},
      ];
      await reject();
      animation.remove('imageCels');
      await Directory('${temp.path}/animation/cels/logo/a')
          .create(recursive: true);
      await reject();
    },
  );
}
