import 'dart:math' as math;
import 'dart:convert';
import 'dart:io';
import 'package:ink_lab/adaptive_study.dart';
import 'package:ink_lab/hybrid_projects.dart';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'dart:typed_data';
import 'package:ink_lab/drawing_palette.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/canvas_preview.dart';

void main() {
  test('capture generated study',()async{
    final dir=await Directory.systemTemp.createTemp();
    try{
      final item=await openAdaptiveStudy(HybridProjects(dir));
      final encoded=base64Encode(await item.cover!.readAsBytes());
      for(int i=0;i<encoded.length;i+=1000) {
        print('BRIDGE-study-true-1-$i=' + encoded.substring(i,(i+1000).clamp(0,encoded.length)));
      }
    }finally{await dir.delete(recursive:true);}
  });
  for (final right in [false, true]) {
    testWidgets('diagonal pull stays joined and reverses on the ${right ? "right" : "left"}', (t) async {
      final doc=Sketch(width:6,height:1);
      doc.addImportedTiles(0,{0:Uint32List(Sketch.tilePixels)..setAll(0,[0xffff0000,0xffff0000,0xff000000,0xffffffff,0xffffffff,0xffffffff])});
      int? mean;
      final palette=drawingPalette(doc,5,onMean:(v)=>mean=v);
      final color=ValueNotifier<List<int>>(palette);
      final boundary = GlobalKey();
      final sign = right ? -1.0 : 1.0;
      final bg = right ? Colors.black : Colors.white;
      await t.pumpWidget(MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: right),
          child: RepaintBoundary(
            key: boundary,
            child: ColoredBox(
              color: bg,
              child: PreviewWindow(
                aspectRatio: .6, palette: color,
                ink: const Color(0xff789aaa),
                artwork: ColoredBox(color: right ? Colors.white : Colors.black),
                onRemove: () => fail('unexpected dismissal'),
              ),
            ),
          ),
        ),
      ));
      final window = find.byKey(const ValueKey('canvas-preview-window'));
      final forming = find.byKey(const ValueKey('canvas-preview-forming'));
      await t.drag(window, Offset(-sign * 820, 0));
      await t.pumpAndSettle();
      final handle = t.getRect(window);
      final drag = await t.startGesture(handle.center);
      for(final mode in ['before','after','one','three','max']){
        final dx=38;
        if(mode!='before'){
          drawingPalette(doc,{'after':5,'one':1,'three':3,'max':10}[mode]!,onMean:(v)=>color.value=[v]);
        }
        await drag.moveTo(handle.center + Offset(sign * dx, 86));
        await t.pumpAndSettle();
        final attached = dx < 56;
        expect(forming, attached ? findsOneWidget : findsNothing);
        if (attached) expect(t.getRect(window), handle);
        final frame = t.getRect(attached ? forming : window);
        final layer = boundary.currentContext!.findRenderObject() as RenderRepaintBoundary;

        await t.runAsync(() async {
          final image = await (layer.debugLayer! as OffsetLayer).toImage(
            Rect.fromLTWH(right ? 680 : 0, handle.center.dy-32, 120, 192), pixelRatio: 2.625);
          final raw = await image.toByteData(format: ui.ImageByteFormat.png);
          final encoded = base64Encode(raw!.buffer.asUint8List());
          for(int i=0;i<encoded.length;i+=1000) {
            print('BRIDGE-$mode-$right-$dx-$i=' + encoded.substring(i,(i+1000).clamp(0,encoded.length)));
          }
          image.dispose();
        });
      }
      await drag.cancel();
      await t.pumpAndSettle();
      expect(t.getRect(window), handle);
    });
  }
}
