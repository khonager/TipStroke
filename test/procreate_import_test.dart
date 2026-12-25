import 'dart:io';
import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/brush_exchange.dart';
import 'package:ink_lab/brush_catalog.dart';
import 'package:ink_lab/procreate_archive.dart';
import 'package:ink_lab/procreate_import.dart';
import 'package:ink_lab/imported_sources.dart';
import 'package:ink_lab/brush_source.dart';
import 'package:ink_lab/stamp_dynamics.dart';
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
  test('nonlinear controls and referenced masks survive exchange and matching edits', () async {
    final data = File('test/fixtures/procreate/Vapor.brush').readAsBytesSync();
    final pack = (await convertProcreate('Vapor.brush', data)).pack;
    final tip = pack.brushes.single;
    expect(tip.size, greaterThan(150));
    expect((tip.spacing * 100).round(), 21);
    expect((tip.dynamics!.value('linearJitter') * 100).round(), 23);
    expect((tip.dynamics!.value('lateralJitter') * 100).round(), 23);
    expect(sourceStatus(tip, false), 'Approximation');
    expect(sourceStatus(tip, true), 'Approximation');
    expect(tip.shapePixels!.toSet().length, greaterThan(100));
    final copy = decodeBrushFile(encodeBrushFile([tip])).brushes.single;
    expect(sourceReference(copy, true), 'Sample-Clouds.png');
    expect(stroke(pack), stroke((group: null, brushes: [copy])));
    copy.source['id'] = 'copy';
    expect(relatedSources([copy], tip, true), [copy]);
    final mask = invertBrushSource(brushSource(copy, grain: true)!);
    supplySource(copy, mask, true);
    expect(relatedSources([copy], tip, true), isEmpty);
    expect(
      sourceStatus(
        decodeBrushFile(encodeBrushFile([copy])).brushes.single,
        true,
      ),
      'Supplied or edited',
    );
    expect(sourceStatus(copy, false), 'Approximation');
  });
  test('axis jitter follows bearing and leaves legacy stamps unchanged', () {
    Offset shift(String axis, double bearing) =>
        StampDynamics({axis: 1}).dab(23, 64, 1, bearing, 0xff000000).offset;
    expect(shift('linearJitter', 0).dy, 0);
    expect(shift('lateralJitter', 0).dx, 0);
    expect(shift('lateralJitter', 1.57079632679).dy, closeTo(0, .0001));
    expect(shift('linearJitter', 0).dx, isNot(0));
    expect(StampDynamics({}).package.containsKey('linearJitter'), false);
  });
  test('mask operations stay bounded, moving grain replays at each setting',()async{
    final result=await convertProcreate('Weave.brush',fixture());
    final tip=result.pack.brushes.single;
    for(final m in maskModes.keys){
      for(final a in [0.0,.3,1.0]){
        for(final b in [0.0,.7,1.0]){
          expect(mixMask(a,b,m),inInclusiveRange(0,1));
        }
      }
    }
    tip.grainOnCanvas=false;
    tip.grainMode=27;
    tip.dynamics!.values.addAll({'grainVariation':.6,'grainFloor':.25,'grainContrast':.2,'grainBrightness':.15,'grainOffset':1,'grainZoom':.25});
    final before=stroke(result.pack);
    tip.dynamics!.values['grainSlip']=.45;
    final after=stroke(result.pack);
    expect(after,isNot(before));
    expect(stroke(decodeBrushFile(encodeBrushFile([tip]))),after);
    tip.grainMode=28;
    expect(stroke(result.pack),isNot(after));
  });
  test('newer keyed fields keep diagnostics and map editable stamp properties',()async{
    // Synthetic NSKeyedArchiver plist from Python plistlib, no vendor assets.
    final a=ZipDecoder().decodeBytes(fixture());
    final z=Archive()..addFile(ArchiveFile.bytes('Brush.archive',base64Decode(
      'YnBsaXN0MDDUAQIDBAUGOz5ZJGFyY2hpdmVyWCRvYmplY3RzVCR0b3BYJHZlcnNpb25fEA9O'
      'U0tleWVkQXJjaGl2ZXKjBwg4VSRudWxs3xAaCQoLDA0ODxAREhMUFRYXGBkaGxwdHh8gISIj'
      'JCUmJygpKissLS4vMDEyMzQ0NDU0NjcwNFYkY2xhc3NcZHluYW1pY3NMb2FkW2R5bmFtaWNz'
      'TWl4XxATZHluYW1pY3NQcmVzc3VyZU1peF8QFGR5bmFtaWNzU3BlZWRPcGFjaXR5XxARZHlu'
      'YW1pY3NTcGVlZFNpemVfEBNkeW5hbWljc1RpbHRPcGFjaXR5XxAXZHluYW1pY3NXZXRBY2N1'
      'bXVsYXRpb25fEBZncmFpbkJsZW5kTW9kZUV4dGVuZGVkXxAQZ3JhaW5EZXB0aEppdHRlclRu'
      'YW1lXxAUcGVuY2lsVGFwZXJFbmRMZW5ndGhfEA9wZW5jaWxUYXBlclNpemVfEBZwZW5jaWxU'
      'YXBlclN0YXJ0TGVuZ3RoW3Bsb3RTcGFjaW5nXxARcGxvdFNwYWNpbmdKaXR0ZXJfEBBwbG90'
      'U3BhY2luZ1NwZWVkXxAacmVuZGVyaW5nTW9kdWxhdGVkVHJhbnNmZXJfEBhyZW5kZXJpbmdS'
      'ZWN1cnNpdmVNaXhpbmddc2hhcGVJbnZlcnRlZF8QEnRleHR1cmVBcHBsaWNhdGlvbl8QD3Rl'
      'eHR1cmVJbnZlcnRlZF8QD3RleHR1cmVNb3ZlbWVudF8QD3RleHR1cmVSb3RhdGlvblt0ZXh0'
      'dXJlWm9vbV8QFHVua25vd25WZXJzaW9uU3dpdGNogAIjP+GZmZmZmZojP81wo9cKPXEjP9wo'
      '9cKPXCkjP+nrhR64UewjP9R64UeuFHsjv+gAAAAAAAAjP9mZmZmZmZoQGyM/zrhR64UeuFhN'
      'aWNhIDcyMSM/8AAAAAAAACM/6uFHrhR64SM/0AAAAAAAACM/0UeuFHrhSCNAEgAAAAAAACPA'
      'DAAAAAAAAAkQACM/1mZmZmZmZiO/4AAAAAAAANE5OlokY2xhc3NuYW1lW1NpbGljYUJydXNo'
      '0Tw9VHJvb3SAARIAAYagAAgAEQAbACQAKQAyAEQASABOAIUAjACZAKUAuwDSAOYA/AEWAS8B'
      'QgFHAV4BcAGJAZUBqQG8AdkB9AICAhcCKQI7Ak0CWQJwAnICewKEAo0ClgKfAqgCsQKzArwC'
      'xQLOAtcC4ALpAvIC+wL8Av4DBwMQAxMDHgMqAy0DMgM0AAAAAAAAAgEAAAAAAAAAPwAAAAAA'
      'AAAAAAAAAAAAAzk='
    )))..addFile(a.findFile('Shape.png')!)..addFile(a.findFile('Grain.png')!);
    final result=await convertProcreate('Random.brush',ZipEncoder().encodeBytes(z));
    final b=decodeBrushFile(encodeBrushFile(result.pack.brushes)).brushes.single;
    expect(b.name,'Mica 721');
    expect(b.dynamics!.value('spacingJitter'),closeTo(.45,.00001));
    expect(b.dynamics!.value('speedSpacing'),closeTo(-.35,.00001));
    expect(b.grainMode,27);
    expect(b.shapePixels!.first,0);
    expect(b.mask!.last,0);
    expect(b.transfer,'Uniform blending');
    expect(b.dynamics!.wetPaint,isTrue);
    for(final e in {'grainSlip':.65,'grainTurn':-.5,'grainZoom':.75,'grainVariation':.24,'dilution':.23,'attack':.44,'pull':.4,'charge':.55,'speedGrowth':.32,'speedOpacity':.81,'leanOpacity':-.75,'taperWidth':.84,'entryLength':1.0}.entries){
      expect(b.dynamics!.value(e.key),closeTo(e.value,.00001));
    }
    expect(b.source['importDiagnostics']['unmappedKeys'],contains('unknownVersionSwitch'));
    expect(b.source['importDiagnostics']['unsupported'],contains('end taper'));
    expect(stroke(result.pack),stroke((group:null,brushes:[b])));
  });
  test('combined tips isolate sibling sources and apply string pressure points', () async {
    final result = await convertProcreate(
      'Paired.brush',
      File('test/fixtures/procreate/Paired.brush').readAsBytesSync(),
    );
    final tip = result.pack.brushes.single;
    expect(tip.name, 'Paired');
    expect(tip.independentMask,isTrue);
    expect(tip.shapePixels!.first, 0);
    expect(tip.mask!.first, 255);
    expect(tip.widthExponent, closeTo(1, .00001));
    expect(tip.opacityExponent, closeTo(1, .00001));
    expect(tip.source['description'], contains('primary tip'));
    expect(tip.source['description'], contains('Custom blend'));
    expect(result.report, contains('primary tip'));
    expect(tip.secondary!.name,'Secondary');
    expect(tip.secondary!.shapePixels!.first,255);
    final pixels=stroke(result.pack);
    final copy=decodeBrushFile(encodeBrushFile([tip]));
    expect(stroke(copy),pixels);
    tip.secondary=null;
    expect(stroke(result.pack),isNot(pixels));
    tip.reset();
    expect(stroke(result.pack),pixels);
    final bad=tip.package();
    bad['stamp']['secondary']['stamp']['secondary']=tip.package();
    expect(()=>LibraryBrush.fromPackage(bad),throwsFormatException);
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
