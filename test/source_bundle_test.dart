import 'dart:io';
import 'dart:typed_data';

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
