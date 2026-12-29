import 'dart:io';
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/brush_exchange.dart';
import 'package:ink_lab/imported_sources.dart';
import 'package:ink_lab/procreate_archive.dart';
import 'package:ink_lab/procreate_import.dart';

Uint8List fixture(String name) =>
    File('test/fixtures/procreate/$name.brush').readAsBytesSync();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final sample = ZipDecoder().decodeBytes(fixture('Weave'));
  final stripes = sample.findFile('Shape.png')!.content;
  final checks = sample.findFile('Grain.png')!.content;
  Uint8List bundle(Map<String, List<int>> files) {
    final a = Archive();
    for (final entry in files.entries) {
      a.addFile(ArchiveFile.bytes(entry.key, entry.value));
    }
    return ZipEncoder().encodeBytes(a);
  }

  test('local source index rejects unsafe paths and overlapping role aliases',(){
    final dir=Directory.systemTemp.createTempSync();
    addTearDown(()=>dir.deleteSync(recursive:true));
    void check(Map<String,List<int>> entries)=>validateSourceIndex(
      File('${dir.path}/s.zip')..writeAsBytesSync(bundle(entries)));
    check({'Shapes/A.png':stripes,'Grains/a.png':checks});
    for(final bad in [
      {'Images/A.png':stripes,'Shapes/a.png':checks},
      {'a.jpg':checks,'Images/A.jpg.png':checks},
      {'../A.png':checks},
      {'QuickLook/a.png':checks},
    ]){expect(()=>check(bad),throwsFormatException);}
  });

  test('separate source ZIP resolves dual references by role and preserves embedded pixels', () async {
    final settings = ZipDecoder()
        .decodeBytes(fixture('Vapor'))
        .findFile('Brush.archive')!
        .content;
    final bytes = bundle({
      'Brush.archive': settings,
      'Shape.png': checks,
      'Sub01/Brush.archive': settings,
    });
    final result = await convertProcreate(
      'Pair.brush',
      bytes,
      sourceLibrary: bundle({
        'User/Images/SAMPLE-CLOUD.png': stripes,
        'Grains/Sample-Clouds.png': checks,
        'Shapes/Sample-Clouds.png': stripes,
        'Images/unrelated.png': [0],
        'QuickLook/Sample-Cloud.png': checks,
      }),
    );
    expect(result.report, contains('3 source slots (2 files)'));
    expect(result.canSupply, isFalse);
    final tip = decodeBrushFile(encodeBrushFile(result.pack.brushes))
        .brushes
        .single;
    expect(sourceStatus(tip, false), 'Embedded');
    expect(sourceStatus(tip.secondary!, false), 'Supplied or edited');
    expect(tip.shapePixels, isNot(tip.secondary!.shapePixels));
    expect(tip.mask, tip.secondary!.mask);
    expect(tip.mask, tip.shapePixels);
  });

  test(
    'separate ZIP reads JPEG luminance and rejects ambiguous or unsafe paths',
    () async {
      final brush = fixture('Atomizer');
      final jpg = img.encodeJpg(
        img.fillRect(
          img.Image(width: 32, height: 32),
          x1: 0,
          y1: 0,
          x2: 15,
          y2: 31,
          color: img.ColorRgb8(255, 255, 255),
        ),
      );
      final result = await convertProcreate(
        'Sample.brush',
        brush,
        sourceLibrary: bundle({'Sample-Spray.jpg': jpg}),
      );
      final pixels = result.pack.brushes.single.shapePixels!;
      expect(pixels.first, greaterThan(220));
      expect(pixels[255], lessThan(32));
      for (final files in [
        {'Images/sample-spray.jpg': jpg, 'Sample-Spray.jpg.png': checks},
        {'Grains/sample-spray.jpg': jpg},
        {'../Images/sample-spray.jpg': jpg},
        {'Images/sample-spray.jpg': Uint8List(12)},
      ]) {
        expect(
          () => readProcreateArchive(brush, sourceLibrary: bundle(files)),
          throwsFormatException,
        );
      }
      expect(isBlankGrain('Blanket.png'), isFalse);
    },
  );

  test('named PNGs stay local to their own component',()async{
    final settings=ZipDecoder().decodeBytes(fixture('Vapor')).findFile('Brush.archive')!.content;
    final bytes=bundle({
      'A/Brush.archive':settings,
      'A/Sample-Cloud.png':stripes,
      'A/Sub07/Brush.archive':settings,
      'A/Sub07/Sample-Cloud.png':checks,
      'A/QuickLook/Sample-Clouds.png':checks,
    });
    final tip=(await convertProcreate('Layers.brushset',bytes)).pack.brushes.single;
    expect(sourceStatus(tip,false),'Embedded');
    expect(sourceStatus(tip.secondary!,false),'Embedded');
    expect(tip.shapePixels,isNot(tip.secondary!.shapePixels));
    expect(sourceStatus(tip,true),'Approximation');
    for(final extra in ['Sub02','Sub01/Sub03']){
      expect(()=>readProcreateArchive(bundle({'Brush.archive':settings,'Sub01/Brush.archive':settings,'$extra/Brush.archive':settings})),throwsFormatException);
    }
  });

  test('outer role folders fill matching references across brushes and honor embedded pixels', () async {
    final bytes = bundle({
      'a.brush': fixture('Atomizer'),
      'folder/b.brush': fixture('Vapor'),
      'c.brush': bundle({
        'Brush.archive': ZipDecoder()
            .decodeBytes(fixture('Atomizer'))
            .findFile('Brush.archive')!
            .content,
        'Shape.png': checks,
      }),
      'Sources/Shapes/sample-spray.jpg.png': stripes,
      'Sources/Grains/Sample-Clouds.png': checks,
      'Sources/Grains/Sample-Cloud.png': stripes,
    });
    final result = await convertProcreate('Collection.zip', bytes);
    expect(result.report, contains('4 source slots (2 files)'));
    final tips = decodeBrushFile(encodeBrushFile(result.pack.brushes)).brushes;
    List<int> corners(Uint8List? p) => [
      for (final i in [0, 255, 255 * 256, 65535]) p![i],
    ];
    expect(corners(tips.first.shapePixels), [255, 0, 255, 0]);
    expect(tips.first.grainDepth, 1);
    final report = sourceChecklist([...tips, ...tips]);
    expect(report, contains('1 requested primary image across'));
    expect(report, contains('Sources/Shapes/Sample-Cloud.png'));
    expect(report, isNot(contains('Sample-Spray')));
    expect(report, isNot(contains('Sources/Grains/')));
    expect(sourceStatus(tips.first, false), 'Supplied or edited');
    expect(sourceStatus(tips[1], false), 'Approximation');
    expect(sourceStatus(tips.last, false), 'Embedded');
    expect(corners(tips.last.shapePixels), [255, 0, 0, 255]);
    for (final tip in tips) {
      expect(corners(tip.mask), [255, 0, 0, 255]);
      expect(sourceStatus(tip, true), 'Supplied or edited');
    }
  });
  test(
    'supplied PNGs have the same path and decode bounds as embedded masks',
    () {
      for (final path in [
        'Sources/Shapes/../outside.png',
        'Sources/Grains/untrusted.png',
      ]) {
        final bytes = bundle({
          'a.brush': fixture('Atomizer'),
          path: [1, 2, 3],
        });
        expect(() => readProcreateArchive(bytes), throwsFormatException);
      }
    },
  );
}
