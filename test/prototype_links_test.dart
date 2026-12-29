import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/editor_chrome.dart';
import 'package:ink_lab/prototype_links.dart';
import 'package:ink_lab/prototype_project.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/sketch_store.dart';

Finder _key(String name) => find.byKey(ValueKey('prototype-$name'));

Future<void> _ready(WidgetTester t) async {
  // Let the real project writer, image codec and cover isolate finish.
  for (var i = 0; i < 300; i++) {
    await t.pump(const Duration(milliseconds: 16));
    if (_key('artwork').evaluate().isNotEmpty &&
        t.widget<IconButton>(_key('close')).onPressed != null)
      return;
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
  }
  fail('The prototype did not load or finish saving');
}

Future<PrototypeProject> _project(WidgetTester t) async {
  final root = Directory.systemTemp.createTempSync('prototype-links-');
  addTearDown(() => root.deleteSync(recursive: true));
  return (await t.runAsync(() async {
    final project = await PrototypeProject.create(
      root,
      'Shop',
      width: 160,
      height: 80,
    );
    await project.add('Cart', const Offset(200, 0));
    await project.add('Receipt', const Offset(400, 0));
    final store = SketchStore(project.artwork(project.start));
    final doc = Sketch();
    expect(await store.open(doc), isTrue);
    doc
      ..galleryRotationQuarterTurns = 1
      ..start(const Offset(68, 50), 1, 0, 0)
      ..finish();
    await store.save(doc);
    return project;
  }))!;
}

Future<void> _open(
  WidgetTester t,
  PrototypeProject project, {
  bool play = false,
}) async {
  await t.pumpWidget(
    MaterialApp(
      theme: tipStrokeTheme(),
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () => Navigator.push(
            context,
            MaterialPageRoute<void>(
              builder: (_) => PrototypeLinks(
                project: project,
                pageId: project.start,
                play: play,
              ),
            ),
          ),
          child: const Text('Open'),
        ),
      ),
    ),
  );
  await t.tap(find.text('Open'));
  await t.pump();
  await t.pump(const Duration(milliseconds: 400));
  await _ready(t);
}

void main() {
  testWidgets(
    'Link editor fits the rotated page, writes only hotspots and supports mouse and touch',
    (t) async {
      final project = await _project(t);
      final from = project.page(project.start);
      final file = project.artwork(from.id);
      final artwork = file.readAsBytesSync();
      await _open(t, project);
      final bounds = t.getRect(_key('artwork'));
      expect(bounds.width / bounds.height, closeTo(.5, .001));
      Offset at(double x, double y) =>
          bounds.topLeft + Offset(bounds.width * x, bounds.height * y);
      await t.dragFrom(at(.15, .1), at(.5, .5) - at(.15, .1));
      await t.pumpAndSettle();
      expect(find.text('Link to screen'), findsOneWidget);
      await t.tap(_key('target:${project.pages[1].id}'));
      await t.pumpAndSettle();
      await _ready(t);
      final first = from.links.single;
      expect(first.target, project.pages[1].id);
      expect(first.rect.left, closeTo(.15, .001));
      expect(first.rect.bottom, closeTo(.5, .001));
      final box = _key('hotspot:${first.id}');
      final interrupted = await t.startGesture(t.getCenter(box));
      await interrupted.moveBy(const Offset(40, 45));
      await interrupted.cancel();
      await _ready(t);
      expect(from.links.single.rect, first.rect);
      final move = await t.startGesture(
        t.getCenter(box),
        kind: PointerDeviceKind.mouse,
      );
      await move.moveBy(const Offset(34, 25));
      await move.up();
      await _ready(t);
      final moved = from.links.single.rect;
      expect(moved.left - first.rect.left, closeTo(34 / bounds.width, .001));
      expect(moved.height, closeTo(first.rect.height, .001));
      await t.dragFrom(
        t.getBottomRight(box) - const Offset(3, 3),
        const Offset(38, 36),
      );
      await _ready(t);
      final resized = from.links.single.rect;
      expect(resized.topLeft, moved.topLeft);
      expect(resized.width, greaterThan(moved.width));
      expect(resized.height, greaterThan(moved.height));
      await t.tap(_key('change-target'));
      await t.pumpAndSettle();
      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();
      expect(from.links.single.target, first.target);
      await t.tap(_key('change-target'));
      await t.pumpAndSettle();
      await t.tap(_key('target:${project.pages[2].id}'));
      await t.pumpAndSettle();
      await _ready(t);
      final saved = (await t.runAsync(
        () => PrototypeProject.open(project.directory),
      ))!;
      final link = saved.page(from.id).links.single;
      expect(
        (link.id, link.target, link.rect),
        (first.id, project.pages[2].id, resized),
      );
      await t.tap(_key('delete-link'));
      await _ready(t);
      expect(from.links, isEmpty);
      expect(file.readAsBytesSync(), artwork);
      await t.tap(_key('close'));
      await t.pumpAndSettle();
      expect(find.text('Open'), findsOneWidget);
    },
  );

  testWidgets(
    'Play follows only hotspots, permits cycles and handles rapid back and close',
    (t) async {
      final project = await _project(t);
      final cart = project.pages[1].id;
      const hit = Rect.fromLTRB(.25, .25, .75, .75);
      await t.runAsync(() async {
        await project.putLink(project.start, cart, hit);
        await project.putLink(cart, project.start, hit);
      });
      await _open(t, project, play: true);
      expect(
        _key('hotspot:${project.page(project.start).links.single.id}'),
        findsNothing,
      );
      await t.tapAt(t.getTopLeft(_key('artwork')) + const Offset(5, 5));
      await t.pump();
      expect(find.text('Page 1'), findsOneWidget);
      for (final title in ['Cart', 'Page 1', 'Cart']) {
        await t.tap(_key('artwork'));
        await _ready(t);
        expect(find.text(title), findsOneWidget);
      }
      await t.tap(_key('play-back'));
      await t.pump();
      await t.tap(_key('play-back'));
      await _ready(t);
      expect(find.text('Cart'), findsOneWidget);
      expect(t.getSize(_key('artwork')).aspectRatio, closeTo(2, .001));
      await t.tap(_key('close'));
      await t.pumpAndSettle();
      expect(find.text('Open'), findsOneWidget);
    },
  );
}
