import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/brush_catalog.dart';
import 'package:ink_lab/brush_exchange.dart';
import 'package:ink_lab/procreate_import.dart';
import 'package:ink_lab/sketch.dart';

import 'source_bundle_test.dart' show fixture;
import 'mask_path_test.dart' show roundStamp;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'maximum transfer preserves archived flow with generated shape',
    () async {
      // Synthetic keyed archive, generated with plistlib. No asset embedded.
      final archive = Archive()
        ..addFile(
          ArchiveFile.bytes(
            'Brush.archive',
            base64Decode(
              'YnBsaXN0MDDUAQIDBAUGGx5ZJGFyY2hpdmVyWCRvYmplY3RzVCR0b3BYJHZlcnNpb25fEA9O'
              'U0tleWVkQXJjaGl2ZXKjBwgYVSRudWxs2AkKCwwNDg8QERITFBUWFhdWJGNsYXNzXxAQYnVu'
              'ZGxlZFNoYXBlUGF0aF8QEmR5bmFtaWNzR2xhemVkRmxvd1RuYW1lW3Bsb3RTcGFjaW5nXxAU'
              'cmVuZGVyaW5nTWF4VHJhbnNmZXJfEBpyZW5kZXJpbmdNb2R1bGF0ZWRUcmFuc2Zlcl8QGHJl'
              'bmRlcmluZ1JlY3Vyc2l2ZU1peGluZ4ACXxASc2FtcGxlLWFjcnlsaWMucG5nIz/TMzMzMzMz'
              'WlNsYXRlIFRlc3QjP4R64UeuFHsJCNEZGlokY2xhc3NuYW1lW1NpbGljYUJydXNo0RwdVHJv'
              'b3SAARIAAYagAAgAEQAbACQAKQAyAEQASABOAF8AZgB5AI4AkwCfALYA0wDuAPABBQEOARkB'
              'IgEjASQBJwEyAT4BQQFGAUgAAAAAAAACAQAAAAAAAAAfAAAAAAAAAAAAAAAAAAABTQ==',
            ),
          ),
        );
      final b = (await convertProcreate(
        'Slate.brush',
        ZipEncoder().encodeBytes(archive),
      )).pack.brushes.single;
      expect(b.transfer, 'Uniform glaze');
      expect(b.shapePixels, isNotNull);
      expect(b.flow, closeTo(.3, 1e-6));
      // The synthetic archive asks for 1% spacing. Only a generated
      // substitute needs the more conservative spacing floor.
      expect(b.spacing, .035);
      final sources = Archive()
        ..addFile(
          ArchiveFile.bytes(
            'Images/sample-acrylic.png',
            ZipDecoder()
                .decodeBytes(fixture('Weave'))
                .findFile('Shape.png')!
                .content,
          ),
        );
      final supplied = (await convertProcreate(
        'Slate.brush',
        ZipEncoder().encodeBytes(archive),
        sourceLibrary: ZipEncoder().encodeBytes(sources),
      )).pack.brushes.single;
      expect(supplied.spacing, closeTo(.01, 1e-6));
      expect(supplied.flow, b.flow);
      b.flow = .096;
      final legacy = decodeBrushFile(encodeBrushFile([b])).brushes.single;
      expect(legacy.flow, .096);
    },
  );
  test(
    'maximum transfer applies pressure, opacity and flow once and caps overlap',
    () async {
      final b = await roundStamp(20, .1)
        ..minOpacity = .2
        ..opacityExponent = 1
        ..opacity = .6
        ..minWidth = 1;
      int center(LibraryBrush b, double p, bool overlap) {
        final s = Sketch(width: 64, height: 64)
          ..tool = DrawingTool.pen
          ..libraryBrush = b
          ..size = 20;
        s.start(const Offset(32, 32), p, 0, 0);
        if (overlap) s.extend(const Offset(40, 32), p, 0, 0);
        s.finish();
        return s.read(32, 32) >>> 24;
      }

      for (final p in [.25, .5, 1.0])
        for (final flow in [.3, 1.0]) {
          b.flow = flow;
          for (final (mode, weight) in [
            ('Light glaze', .55),
            ('Uniform glaze', .7 + .3 * p),
          ]) {
            b.transfer = mode;
            final expected = (255 * .6 * (.2 + .8 * p) * flow * weight).round();
            expect(center(b, p, false), expected);
            expect(center(b, p, true), expected);
          }
          b.transfer = 'Intense glaze';
          expect(center(b, p, true), greaterThan(center(b, p, false)));
        }
    },
  );
}
