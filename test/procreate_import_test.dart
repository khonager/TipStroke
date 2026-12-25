import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/brush_exchange.dart';
import 'package:ink_lab/procreate_archive.dart';
import 'package:ink_lab/procreate_import.dart';
import 'package:ink_lab/sketch.dart';

Uint8List fixture([String suffix = 'brush']) =>
    File('test/fixtures/procreate/Weave.$suffix').readAsBytesSync();

List<int> stroke(BrushPack pack) {
  final s = Sketch(width: 220, height: 128)
    ..tool = DrawingTool.pen
    ..libraryBrush = pack.brushes.first
    ..size = 32
    ..color = 0xff994422;
  s.start(const Offset(20, 64), .25, 0, 0);
  for (int x = 21; x <= 200; x++) {
    s.extend(Offset(x.toDouble(), 64), .25 + (x - 20) / 240, .45, 0);
  }
  s.finish();
  return [
    for (int y = 0; y < 128; y++)
      for (int x = 0; x < 220; x++) s.read(x, y),
  ];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('combined tips keep only primary sibling sources and apply string pressure points', () async {
    final result = await convertProcreate(
      'Paired.brush',
      File('test/fixtures/procreate/Paired.brush').readAsBytesSync(),
    );
    final tip = result.pack.brushes.single;
    expect(tip.name, 'Paired');
    expect(tip.shapePixels!.first, 0);
    expect(tip.mask!.first, 255);
    expect(tip.widthExponent, closeTo(1, .00001));
    expect(tip.opacityExponent, closeTo(1, .00001));
    expect(tip.source['description'], contains('primary tip'));
    expect(tip.source['description'], contains('Custom blend'));
    expect(result.report, contains('primary tip'));
  });
  test(
    'ZIP accepts one collection level and enforces a global brush limit',
    () async {
      Uint8List wrap(Map<String, Uint8List> files) {
        final a = Archive();
        files.forEach(
          (name, bytes) => a.addFile(ArchiveFile.bytes(name, bytes)),
        );
        return ZipEncoder().encodeBytes(a);
      }

      final bytes = wrap({
        'Inks/one.BRUSH': fixture(),
        'Inks/._one.BRUSH': Uint8List(3),
        '__MACOSX/._Untitled.brush': Uint8List(4),
        'set.brushset': fixture('brushset'),
      });
      final pack = (await convertProcreate('My Inks.ZIP', bytes)).pack;
      expect(pack.group, 'My Inks');
      expect(pack.brushes.map((b) => b.id).toSet(), hasLength(3));
      expect(pack.brushes.map((b) => b.name), ['Weave 絹', 'Weave 絹', 'Plain']);
      expect(
        () => readProcreateArchive(wrap({'more.brush': bytes})),
        throwsFormatException,
      );
      final one = fixture('brushset');
      expect(
        () => readProcreateArchive(
          wrap({for (int i = 0; i < 101; i++) '$i.brushset': one}),
        ),
        throwsFormatException,
      );
    },
  );
  test(
    'single brush decodes real keyed references, masks and pressure response',
    () async {
      final result = await convertProcreate('weave.BRUSH', fixture());
      final pack = result.pack;
      expect(pack.group, isNull);
      final b = pack.brushes.single;
      expect(b.name, 'Weave 絹');
      expect(b.source['description'], contains('wetEdgesAmount'));
      expect(b.spacing, .22);
      expect(b.widthExponent, 2);
      expect(b.minWidth, closeTo(.2, .00001));
      expect(b.minOpacity, .6);
      expect(b.flow, .7);
      expect(b.tiltSize, .3);
      expect(b.angle, closeTo(.5, .0001));
      expect(b.dynamics!.value('count'), 2);
      expect(b.dynamics!.value('rotationJitter'), 45);
      expect(b.dynamics!.followDirection, isTrue);
      expect(b.shapePixels!.first, 255);
      expect(b.shapePixels!.last, 0);
      expect(b.mask!.last, 255);
      expect(b.grainScale, 32);
      final first = stroke(pack);
      expect(first.where((pixel) => pixel != 0), isNotEmpty);
      expect(stroke(decodeBrushFile(encodeBrushFile([b]))), first);
      b.grainDepth = 0;
      expect(stroke(pack), isNot(equals(first)));
      b.reset();
      expect(stroke(pack), first);
      b.shape = 'ROUND';
      expect(stroke(pack), isNot(equals(first)));
    },
  );
  test('set skips Reset and keeps missing sources separate', () async {
    final result = await convertProcreate(
      'Weave.brushset',
      fixture('brushset'),
    );
    expect(result.pack.group, 'Weave');
    expect(result.pack.brushes.map((b) => b.name), ['Weave 絹', 'Plain']);
    expect(result.pack.brushes.last.shape, 'ROUND');
    expect(result.pack.brushes.last.mask, isNull);
    expect(
      result.pack.brushes.last.source['description'],
      contains('No embedded shape'),
    );
  });
  test(
    'rejects invalid paths, corrupt records, oversized PNG and duplicate names',
    () {
      final src = ZipDecoder().decodeBytes(fixture());
      final settings = src.findFile('Brush.archive')!.content;
      final shape = src.findFile('Shape.png')!.content;
      ByteData.sublistView(shape).setUint32(16, 4097);
      for (final extra in [
        '../Shape.png',
        '/Shape.png',
        'x\\Shape.png',
        'BRUSH.archive',
        'Shape.png',
      ]) {
        final zip = Archive()
          ..addFile(ArchiveFile.bytes('Brush.archive', settings))
          ..addFile(ArchiveFile.bytes(extra, shape));
        expect(
          () => readProcreateArchive(ZipEncoder().encodeBytes(zip)),
          throwsFormatException,
          reason: extra,
        );
      }
      settings[0] = 0;
      expect(
        () => readProcreateArchive(
          ZipEncoder().encodeBytes(
            Archive()..addFile(ArchiveFile.bytes('Brush.archive', settings)),
          ),
        ),
        throwsFormatException,
      );
      expect(() => readProcreateArchive(Uint8List(15)), throwsFormatException);
    },
  );
  test('bounds deflated output independently of central directory claims and verifies CRC', () {
    for (final (field, value) in [(24, 1), (24, 1048577), (16, 0)]) {
      final data = fixture();
      final b = ByteData.sublistView(data);
      final start = b.getUint32(data.length - 6, Endian.little);
      b.setUint32(start + field, value, Endian.little);
      expect(() => readProcreateArchive(data), throwsFormatException);
    }
  });
}
