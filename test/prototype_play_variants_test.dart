import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/editor_chrome.dart';
import 'package:ink_lab/prototype_links.dart';
import 'package:ink_lab/prototype_project.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/sketch_store.dart';

Finder _key(String name) => find.byKey(ValueKey('prototype-$name'));

Future<PrototypeProject> _seed(WidgetTester t) async {
  final root = Directory.systemTemp.createTempSync('prototype-layout-');
  addTearDown(() => root.deleteSync(recursive: true));
  return (await t.runAsync(() async {
    final project = await PrototypeProject.create(
      root,
      'Shop',
      width: 80,
      height: 160,
    );
    final home = project.start;
    final cart = await project.add('Cart', const Offset(250, 0));
    final receipt = await project.add('Receipt', const Offset(500, 0));
    await project.addAlternate(home);
    await project.addAlternate(receipt.id);
    final store = SketchStore(project.artwork(home, alternate: true));
    final landscape = Sketch();
    expect(await store.open(landscape), isTrue);
    landscape.setBackground(0xffff0000, 1);
    await store.save(landscape);
    // The same touch on the home page has different destinations by layout.
    const corner = Rect.fromLTRB(.05, .1, .25, .4);
    await project.putLink(home, receipt.id, corner);
    await project.putLink(home, cart.id, corner, alternate: true);
    await project.putLink(cart.id, receipt.id, corner);
    return project;
  }))!;
}

Future<void> _ready(WidgetTester t) async {
  for (var i = 0; i < 300; i++) {
    await t.pump(const Duration(milliseconds: 16));
    if (_key('artwork').evaluate().isNotEmpty &&
        t.widget<IconButton>(_key('close')).onPressed != null)
      return;
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
  }
  fail('Screen did not load or save');
}

Widget _app(
  PrototypeProject project,
  String pageId, {
  bool play = false,
  bool alternate = true,
}) => MaterialApp(
  theme: tipStrokeTheme(),
  home: PrototypeLinks(
    key: ValueKey(pageId),
    project: project,
    pageId: pageId,
    play: play,
    alternate: alternate,
  ),
);

Future<void> _tap(WidgetTester t, double x, double y) async {
  final box = t.getRect(_key('artwork'));
  await t.tapAt(box.topLeft + Offset(x * box.width, y * box.height));
  await _ready(t);
}

ui.Image _image(WidgetTester t) => t
    .widget<RawImage>(
      find.descendant(of: _key('artwork'), matching: find.byType(RawImage)),
    )
    .image!;

void main() {
  testWidgets(
    'Play uses authored artwork and links, inverts preview taps and restores layout on Back',
    (t) async {
      final project = await _seed(t);
      final manifest = File('${project.directory.path}/prototype.json');
      final before = manifest.readAsBytesSync();
      await t.pumpWidget(
        _app(project, project.start, play: true, alternate: false),
      );
      await _ready(t);
      expect(t.getSize(_key('artwork')).aspectRatio, closeTo(.5, .001));
      // Toggle again before the preceding read can paint.
      for (var i = 0; i < 3; i++) {
        await t.tap(_key('play-rotate'));
        await t.pump();
      }
      await _ready(t);
      expect(find.text('Rotated preview'), findsNothing);
      final alternate = _image(t);
      expect((alternate.width, alternate.height), (160, 80));
      final red = await t.runAsync(
        () async =>
            (await alternate.toByteData(format: ui.ImageByteFormat.rawRgba))!
                .getUint32(0),
      );
      expect(red, 0xff0000ff);
      await _tap(t, .15, .25);
      expect(find.text('Cart'), findsOneWidget);
      expect(find.text('Rotated preview'), findsOneWidget);
      expect(t.getSize(_key('artwork')).aspectRatio, closeTo(2, .001));
      // A preview-only rotation reuses the original decoded portrait image.
      final original = _image(t);
      expect((original.width, original.height), (80, 160));
      await t.tap(_key('play-rotate'));
      await _ready(t);
      expect(_image(t), same(original));
      expect(find.text('Rotated preview'), findsNothing);
      await t.tap(_key('play-rotate'));
      await _ready(t);
      await _tap(t, .15, .25);
      expect(find.text('Cart'), findsOneWidget);
      await _tap(t, .75, .15); // clockwise (.15, .25) -> (.75, .15)
      expect(find.text('Receipt'), findsOneWidget);
      expect(find.text('Rotated preview'), findsNothing);
      expect(t.getSize(_key('artwork')).aspectRatio, closeTo(2, .001));
      await t.tap(_key('play-rotate'));
      await _ready(t);
      expect(t.getSize(_key('artwork')).aspectRatio, closeTo(.5, .001));
      await t.tap(_key('play-back'));
      await _ready(t);
      expect(find.text('Cart'), findsOneWidget);
      expect(find.text('Rotated preview'), findsOneWidget);
      await t.tap(_key('play-back'));
      await _ready(t);
      expect((_image(t).width, _image(t).height), (160, 80));
      await t.tap(_key('play-rotate'));
      await _ready(t);
      await _tap(t, .15, .25);
      expect(find.text('Receipt'), findsOneWidget);
      expect(t.getSize(_key('artwork')).aspectRatio, closeTo(.5, .001));
      expect(manifest.readAsBytesSync(), before);
      expect(project.hasAlternate(project.pages[1].id), isFalse);
    },
  );

  testWidgets('Edit cannot write to a rotated preview or the other layout', (
    t,
  ) async {
    final project = await _seed(t);
    final home = project.start;
    final main = project.linksFor(home).single;
    final alternate = project.linksFor(home, alternate: true).single;
    await t.pumpWidget(_app(project, project.pages[1].id));
    await t.pump();
    expect(_key('artwork'), findsNothing);
    expect(find.text('Create this layout on the board first.'), findsOneWidget);
    await t.pumpWidget(_app(project, home));
    await _ready(t);
    expect(_key('play-rotate'), findsNothing);
    expect(_key('hotspot:${main.id}'), findsNothing);
    final box = _key('hotspot:${alternate.id}');
    final position = t.getCenter(box);
    await t.dragFrom(position, const Offset(70, 45));
    await _ready(t);
    expect(
      project.linksFor(home, alternate: true).single.rect,
      isNot(alternate.rect),
    );
    expect(project.linksFor(home).single.rect, main.rect);
    await t.tap(_key('delete-link'));
    await _ready(t);
    final saved = (await t.runAsync(
      () => PrototypeProject.open(project.directory),
    ))!;
    expect(saved.linksFor(home, alternate: true), isEmpty);
    expect(saved.linksFor(home).single.id, main.id);
  });
}
