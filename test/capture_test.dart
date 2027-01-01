import 'package:flutter/services.dart';
import 'dart:convert';
import 'dart:ui' as ui;
import 'package:flutter/rendering.dart';
import 'package:ink_lab/editor_chrome.dart';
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
  for (final kind in [PointerDeviceKind.mouse]) {
    final existing = kind == PointerDeviceKind.touch;
    testWidgets('mixed projects stack together with ${kind.name}', (
      t,
    ) async {
      await t.binding.setSurfaceSize(Size(existing ? 380 : 680, 560));
      addTearDown(() => t.binding.setSurfaceSize(null));
      final support = Directory.systemTemp.createTempSync('gallery-multidrag');
      addTearDown(() => support.deleteSync(recursive: true));
      final store = GalleryStore(Directory('${support.path}/flutter-ink-lab'));
      final layout = GalleryLayout(store.root);
      final projects = <GalleryProject>[];
      final original = <String, String>{};
      await t.runAsync(() async {
        final fonts = Platform.environment['FLUTTER_ROOT']!;
        for (final (family, file) in [
          ('Roboto', 'Roboto-Regular.ttf'), ('MaterialIcons', 'MaterialIcons-Regular.otf'),
        ]) {
          final data = File('$fonts/bin/cache/artifacts/material_fonts/$file').readAsBytesSync();
          await (FontLoader(family)..addFont(Future.value(ByteData.sublistView(data)))).load();
        }
        await store.initialize();
        for (final name in ['Study', 'Draft']) {
          final p = await store.create(
            name,
            initializeDrawing: (file) async {
              final doc = Sketch(width: 48, height: 32);
              doc.setBackground(name == 'Study' ? 0xff177b8c : 0xffbc6248, 1);
              await SketchStore(file).save(doc);
              await saveGalleryThumbnail(doc, file);
            },
          );
          original[p.id] = await p.sketchFile.readAsString();
          projects.add(p);
        }
        if (existing) layout.move(projects.last.id, layout.addStack('Album'));
        final hybrid = await HybridProjects(store.root).create('Clouds', adaptive: true);
        final board = await PrototypeProject.create(Directory('${store.root.path}/prototypes'), 'Storyboard', width: 128, height: 64);
        final art = board.artwork(board.start);
        final page = Sketch(width: 128, height: 64);
        final pageStore = SketchStore(art);
        expect(await pageStore.open(page),isTrue);
        page.setBackground(0xff465ca0,1);
        await pageStore.save(page);
        await saveGalleryThumbnail(page,art);
        await File('${projects.first.directory.path}/thumbnail.png').copy('${hybrid.canvas.path}/cover.png');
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

      final boundary = GlobalKey();
      Future<void> open() async {
        await t.pumpWidget(
          RepaintBoundary(key: boundary, child: MaterialApp(debugShowCheckedModeBanner:false,theme:tipStrokeTheme(),
            home: GalleryPage(
              supportDirectory: support,
              editor: (_) => const SizedBox(),
            ),
          )),
        );
        await ready();
      }


      await open();
      for(int i=0;i<12;i++){
        await t.runAsync(()=>Future<void>.delayed(const Duration(milliseconds:40)));
        await t.pump(const Duration(milliseconds:50));
      }
      final layer = boundary.currentContext!.findRenderObject() as RenderRepaintBoundary;
      await t.runAsync(() async {
        final image = await layer.toImage();
        final raw = await image.toByteData(format: ui.ImageByteFormat.png);
        final encoded = base64Encode(raw!.buffer.asUint8List());
        const stage = String.fromEnvironment('STAGE');
        for(int i=0;i<encoded.length;i+=1000) {
          print('MIX-$stage-$i=' + encoded.substring(i,(i+1000).clamp(0,encoded.length)));
        }
        image.dispose();
      });
      await t.pumpWidget(const SizedBox.shrink());
    });
  }
}
