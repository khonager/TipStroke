import 'dart:convert';
import 'dart:ui' as ui;
import 'package:flutter/rendering.dart';
import 'package:ink_lab/adaptive_study.dart';
import 'package:ink_lab/gallery_linked.dart';
import 'package:ink_lab/hybrid_projects.dart';
import 'package:ink_lab/prototype_project.dart';
import 'dart:io';
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/gallery_layout.dart';
import 'package:ink_lab/gallery_page.dart';
import 'package:ink_lab/gallery_store.dart';
import 'package:ink_lab/gallery_thumbnail.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/sketch_store.dart';

void main() {
  for (final kind in [PointerDeviceKind.touch, PointerDeviceKind.mouse]) {
    final existing = kind == PointerDeviceKind.touch;
    testWidgets('mixed projects stack together with ${kind.name}', (
      t,
    ) async {
      await t.binding.setSurfaceSize(Size(existing ? 380 : 1024, 780));
      addTearDown(() => t.binding.setSurfaceSize(null));
      final support = Directory.systemTemp.createTempSync('gallery-multidrag');
      addTearDown(() => support.deleteSync(recursive: true));
      final store = GalleryStore(Directory('${support.path}/flutter-ink-lab'));
      final layout = GalleryLayout(store.root);
      final projects = <GalleryProject>[];
      final original = <String, String>{};
      await t.runAsync(() async {
        await store.initialize();
        for (final name in ['B', 'D']) {
          final p = await store.create(
            name,
            initializeDrawing: (file) async {
              final doc = Sketch(width: 48, height: 32);
              doc..color=0xff3c8590..size=6..start(const Offset(6,8),1,0,0)..extend(const Offset(40,25),1,0,0)..finish();
              await SketchStore(file).save(doc);
              await saveGalleryThumbnail(doc, file);
            },
          );
          original[p.id] = await p.sketchFile.readAsString();
          projects.add(p);
        }
        if (existing) layout.move(projects.last.id, layout.addStack('Album'));
        final hybrid = await openAdaptiveStudy(HybridProjects(store.root));
        final board = await PrototypeProject.create(Directory('${store.root.path}/prototypes'), 'A', width: 128, height: 64);
        final id = board.directory.uri.pathSegments.lastWhere((s) => s.isNotEmpty);
        layout.order.addAll(['gallery-prototype:$id', projects.first.id, 'gallery-hybrid:${hybrid.id}', projects.last.id]);
        await layout.save();
      });
      final [a, b, c, d] = layout.order.where((id) => !layout.stacks.containsKey(id)).toList();
      final destination = existing ? layout.stacks.keys.single : b;
      Finder card(String id) => find.byKey(ValueKey('drop-$id'));
      Future<void> ready() async {
        await t.pump();
        for (
          var i = 0;
          i < 250 &&
              (find.byType(GridView).evaluate().isEmpty ||
                  find.byType(LinearProgressIndicator).evaluate().isNotEmpty);
          i++
        ) {
          await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await t.pump(const Duration(milliseconds: 30));
        }
        await t.pumpAndSettle();
      }

      final boundary=GlobalKey();
      Future<void> open() async {
        await t.pumpWidget(
          RepaintBoundary(key:boundary,child:MaterialApp(
            home: GalleryPage(
              supportDirectory: support,
              editor: (_) => const SizedBox(),
            ),
          ),
        ));
        await ready();
      }

      Future<void> drag(String id, String target, {bool cancel = false}) async {
        final gesture = await t.startGesture(t.getCenter(card(id)), kind: kind);
        await t.pump(const Duration(milliseconds: 600));
        await gesture.moveTo(t.getCenter(card(target)));
        await t.pump();
        if (cancel) {
          await gesture.cancel();
        } else {
          await gesture.up();
        }
        await ready();
      }

      await open();
      for(int i=0;i<15;i++){
        await t.runAsync(()=>Future<void>.delayed(const Duration(milliseconds:25)));
        await t.pump(const Duration(milliseconds:30));
      }
      final root=boundary.currentContext!.findRenderObject() as RenderRepaintBoundary;
      await t.runAsync(()async{
        final pic=await root.toImage();
        final b=base64Encode((await pic.toByteData(format:ui.ImageByteFormat.png))!.buffer.asUint8List());
        pic.dispose();
        for(var i=0;i<b.length;i+=1000){
          print('BRIDGE-${Platform.environment['SHOT']}-$existing-1-$i='+b.substring(i,(i+1000).clamp(0,b.length)));
        }
      });
      await t.pumpWidget(const SizedBox.shrink());
    });
  }
}
