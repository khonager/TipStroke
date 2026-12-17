import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:ink_lab/brush_configurations.dart';
import 'package:ink_lab/brush_exchange.dart';
import 'package:ink_lab/brush_library_panel.dart';
import 'package:ink_lab/editor_chrome.dart';
import 'package:ink_lab/gallery_resample.dart';
import 'package:ink_lab/sketch.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final pack = decodeBrushFile(
    Uint8List.sublistView(
      await rootBundle.load('assets/brushes/Experimental.tipbrushpack'),
    ),
  );
  final rows = <Widget>[];
  for (final b in pack.brushes.where(
    (b) => b.plume != null || b.name == 'Fire stamp',
  )) {
    for (final e
        in (b.plume == null
                ? {'Old fire': <String, dynamic>{}}
                : configurations(b))
            .entries) {
      b.restore({...b.preferences(), ...e.value});
      final doc = Sketch(width: 680, height: 200)
        ..tool = DrawingTool.pen
        ..libraryBrush = b
        ..color = b.plume == null ? 0xffff5110 : 0xffb16d39
        ..size = 98;
      final watch = Stopwatch()..start();
      for (int j = 0; j <= 96; j++) {
        final t = j / 96;
        final pt = Offset(
          40 + 530 * t,
          (b.plume?.fire == true ? 143 : 99) + sin(t * 6.28) * 24,
        );
        final pressure = .25 + .75 * sin(t * pi);
        if (j == 0) {
          doc.start(pt, pressure, 0, 0);
        } else {
          doc.extend(pt, pressure, 0, 0);
        }
      }
      doc.finish();
      debugPrint('Review ${e.key} ${watch.elapsedMilliseconds} ms');
      final bytes = Uint8List(680 * 200 * 4);
      for (int i = 0; i < 680 * 200; i++) {
        final c = doc.read(i % 680, i ~/ 680);
        bytes[i * 4] = c >> 16;
        bytes[i * 4 + 1] = c >> 8;
        bytes[i * 4 + 2] = c;
        bytes[i * 4 + 3] = c >> 24;
      }
      final image = await decodePreviewPixels(bytes, 680, 200);
      rows.add(
        Expanded(
          child: Builder(
            builder: (context) => GestureDetector(
              onTap: () {
                b.restore({...b.preferences(), ...e.value});
                tuneLibraryBrush(context, b, true, (_) {}, () {});
              },
              child: Row(
                children: [
                  SizedBox(width: 90, child: Text(e.key)),
                  for (final c in [0xff181922, 0xfff5f0e5])
                    Expanded(
                      child: ColoredBox(
                        color: Color(c),
                        child: RawImage(image: image, fit: BoxFit.contain),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
    }
  }
  runApp(
    MaterialApp(
      theme: tipStrokeTheme(),
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        body: SafeArea(child: Column(children: rows)),
      ),
    ),
  );
}
