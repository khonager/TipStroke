import 'dart:io';
import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:flutter/material.dart' show MaterialApp, Scaffold, Center;
import 'dart:math' as math;
import 'dart:ui';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/brush_catalog.dart';
import 'package:ink_lab/brush_preferences.dart';
import 'package:ink_lab/brush_specimen.dart';
import 'package:ink_lab/sketch.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late List<LibraryBrush> brushes;
  LibraryBrush brush(String id) => brushes.singleWhere((b) => b.id == id);
  setUp(() {
    brushes = LibraryBrush.parse(
      File('assets/brushes/android_presets.json').readAsStringSync(),
    );
  });
  test('retired nib choices resolve to editable tips without retuning them', () {
    final prefs = BrushPreferences(File('unused'), brushes);
    final round = brush('jetpack-round-v1')..size = 47;
    for (final (old, id) in [
      ('direct', 'jetpack-round-v1'),
      ('stabilized', 'jetpack-round-v1'),
      ('pressure', 'ink-v1'),
      ('chisel', 'calligraphy-v1'),
      ('tiltShading', 'pencil-v1'),
      ('pencil', 'pencil-v1'),
    ]) {
      prefs.penNib = old;
      expect(prefs.editorPen, same(brush(id)));
    }
    prefs.penNib = 'direct';
    prefs.setHidden(round, true);
    expect(prefs.editorPen, same(brush('ink-v1')));
    prefs.penId = 'airbrush-v1';
    expect(prefs.editorPen, same(brush('airbrush-v1')));
    expect(round.size, 47);
  });

  test(
    'overlapping editor saves retain the last requested snapshot and recover from a failed write',
    () async {
      final dir = Directory.systemTemp.createTempSync('brush-write-order');
      addTearDown(() => dir.deleteSync(recursive: true));
      final parent = File('${dir.path}/editor')..writeAsStringSync('occupied');
      final file = File('${parent.path}/brushes.json');
      final first = BrushPreferences(file, brushes);
      await expectLater(first.save(), throwsA(isA<FileSystemException>()));
      parent.deleteSync();
      first.tips.sizes['pen'] = 7;
      final older = first.save();
      final second = BrushPreferences(file, brushes);
      second.tips.sizes['pen'] = 21;
      second.favorites.add(brushes.last.id);
      final latest = second.save();
      second.tips.sizes['pen'] = 42;
      second.favorites.clear();
      final reopened = await BrushPreferences.load(file.parent);
      expect(reopened.tips.sizes['pen'], 21);
      await Future.wait([older, latest]);
      final saved = jsonDecode(file.readAsStringSync()) as Map;
      expect(saved['tipAdjustments']['sizes']['pen'], 21);
      expect(saved['favorites'], [brushes.last.id]);
    },
  );
  testWidgets(
    'drawing pad replays hand-drawn strokes with edited settings and clears independently',
    (tester) async {
      final brush = brushes.first..size = 5;
      Future<void> pad(int revision) => tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: BrushTestPad(brush: brush, revision: revision),
            ),
          ),
        ),
      );
      final specimen = find.byType(BrushSpecimen);
      Future<int> painted() async {
        final view = tester.widget<BrushSpecimen>(specimen);
        final rgba = await view.sample!(brush);
        int count = 0;
        for (int i = 3; i < rgba.length; i += 4) {
          if (rgba[i] > 0) count++;
        }
        return count;
      }

      await pad(0);
      await tester.dragFrom(tester.getCenter(specimen), const Offset(45, 10));
      await tester.pump();
      final initial = await painted();
      expect(initial, greaterThan(0));
      brush.size = 18;
      await pad(1);
      expect(await painted(), greaterThan(initial));
      await tester.tap(find.byTooltip('Clear drawing pad'));
      await tester.pump();
      expect(await painted(), 0);
      await tester.tap(find.byTooltip('Show sample stroke'));
      await tester.pump();
      expect(tester.widget<BrushSpecimen>(specimen).sample, isNull);
    },
  );
  test('sample strokes use the selected canvas color', () async {
    final brush = brushes.firstWhere((b) => b.id == 'ink-v1');
    final rgba = await renderBrushSample(brush, color: 0xffc04020);
    final painted = [
      for (int i = 0; i < rgba.length; i += 4)
        if (rgba[i + 3] > 128) i,
    ];
    expect(painted, isNotEmpty);
    for (final offset in painted) {
      expect(rgba.sublist(offset, offset + 3), [192, 64, 32]);
    }
  });
  test(
    'Ink taper follows tip widths per second and stamp taper follows document speed',
    () {
      final ink = brushes.firstWhere((b) => b.configurableInk)..speedTaper = 1;
      final stamp = brushes.firstWhere((b) => b.dynamics != null)
        ..speedTaper = 1;
      expect(ink.widthAtSpeed(180, 10), closeTo(.2, 1e-8));
      expect(ink.widthAtSpeed(180, 20), closeTo(.6, 1e-8));
      expect(stamp.widthAtSpeed(1250, 10), .5);
      expect(stamp.widthAtSpeed(1250, 20), .5);
      expect(stamp.widthAtSpeed(5000, 20), closeTo(.15, 1e-8));
      final legacyInk = brush('ink-v1')..speedTaper = 1;
      final graphite = brush('pencil-v1')..speedTaper = 1;
      expect(legacyInk.widthAtSpeed(1250, 20), closeTo(.86, 1e-8));
      expect(
        legacyInk.widthAtSpeed(2500, 20, erasing: true),
        closeTo(.35, 1e-8),
      );
      expect(graphite.widthAtSpeed(1250, 20), closeTo(.675, 1e-8));
    },
  );
  test(
    'Ink roundness, texture, distinct stamps and overlap affect the actual pixels',
    () {
      final brush = brushes.firstWhere((b) => b.id == 'jetpack-round-v1')
        ..aspect = 1
        ..minOpacity = 1
        ..opacity = .5
        ..flow = 1
        ..minWidth = 1;
      Sketch render({bool move = false, double tilt = 0}) {
        final doc = Sketch(width: 128, height: 100)
          ..tool = DrawingTool.pen
          ..libraryBrush = LibraryBrush.fromPackage(brush.package())
          ..size = 20;
        doc.start(const Offset(30, 50), 1, tilt, 0);
        if (move) {
          for (int x = 31; x <= 100; x++) {
            doc.extend(Offset(x.toDouble(), 50), 1, tilt, 0);
          }
        }
        doc.finish();
        return doc;
      }

      brush.inkRounding = 0;
      expect(render().read(38, 58), isNot(0));
      brush.inkRounding = 1;
      expect(render().read(38, 58), 0);
      brush.tiltSize = 1;
      expect(render(tilt: 1.2).read(30, 66), isNot(0));
      brush.spacing = 2;
      expect(render(move: true).read(48, 50) >>> 24, closeTo(128, 1));
      brush.inkParticles = true;
      expect(render(move: true).read(48, 50), 0);
      brush.spacing = .1;
      brush.inkBuildup = true;
      expect(render(move: true).read(48, 50) >>> 24, greaterThan(200));
      brush.inkTexture = 'SOFT';
      final soft = render();
      expect(soft.read(35, 50) >>> 24, lessThan(soft.read(30, 50) >>> 24));
      expect(soft.read(39, 59), 0);
    },
  );
  test(
    'oval, bristle and rotated square stamps retain their native footprints',
    () {
      final brush = brushes.firstWhere((b) => b.source['stamp'] != null)
        ..aspect = 1
        ..angle = 0
        ..hardness = 1
        ..shape = 'OVAL';
      Sketch mark() {
        final doc = Sketch(width: 100, height: 100)
          ..tool = DrawingTool.pen
          ..libraryBrush = brush
          ..size = 40;
        doc.start(const Offset(50, 50), 1, 0, 0);
        doc.finish();
        return doc;
      }

      final oval = mark();
      expect(oval.read(66, 50), isNot(0));
      expect(oval.read(50, 66), 0);
      brush
        ..shape = 'SQUARE'
        ..angle = math.pi / 4;
      final square = mark();
      expect(square.read(75, 50), isNot(0));
      expect(square.read(50, 75), isNot(0));
      brush.shape = 'BRISTLES';
      expect(brush.shapeAt(-1, -1), 1);
      expect(brush.shapeAt(-1 + 4 / 128, -1), closeTo(.08, .003));
    },
  );
  test(
    'stamp tilt survives exchange and expands both axes up to the native full tilt angle',
    () {
      final brush = brushes.firstWhere((b) => b.source['stamp'] != null)
        ..aspect = 1
        ..shape = 'ROUND'
        ..tiltSize = 1;
      final restored = LibraryBrush.fromPackage(brush.package());
      expect(restored.tiltSize, 1);
      Rect mark(double tilt) {
        final doc = Sketch(width: 100, height: 100)
          ..tool = DrawingTool.pen
          ..libraryBrush = restored
          ..size = 20;
        doc.start(const Offset(50, 50), 1, tilt, 0);
        doc.finish();
        Rect? bounds;
        for (int y = 0; y < 100; y++) {
          for (int x = 0; x < 100; x++) {
            if (doc.read(x, y) >>> 24 < 16) continue;
            final pixel = Rect.fromLTWH(x.toDouble(), y.toDouble(), 1, 1);
            bounds = bounds?.expandToInclude(pixel) ?? pixel;
          }
        }
        return bounds!;
      }

      final upright = mark(0), full = mark(1.2);
      expect(full.width, closeTo(2 * upright.width, 3));
      expect(full.height, closeTo(2 * upright.height, 3));
      expect(mark(1.5), full);
    },
  );
  test('a fresh chooser starts with native favorites and respects an empty native list', () async {
    final directory = Directory.systemTemp.createTempSync('tip-fresh-favorites');
    addTearDown(() => directory.deleteSync(recursive: true));
    const channel = MethodChannel('dev.tipstroke/media');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final legacy = <String, Object>{};
    messenger.setMockMethodCallHandler(channel, (_) async => legacy);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    expect((await BrushPreferences.load(directory)).favorites.toList(),
        ['pencil-v1', 'ink-v1', 'airbrush-v1']);
    legacy['favorites'] = '[]';
    expect((await BrushPreferences.load(directory)).favorites, isEmpty);
  });

  test(
    'native favorites and gallery order keep their order and respect shared choices',
    () async {
      final dir = Directory.systemTemp.createTempSync(
        'tipstroke-native-tip-order',
      );
      addTearDown(() => dir.deleteSync(recursive: true));
      const channel = MethodChannel('dev.tipstroke/media');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final ids = brushes.take(3).map((b) => b.id).toList().reversed.toList();
      final values = <String, Object>{
        'favorites': jsonEncode([ids.last, ids.first, ids.last]),
        'libraryOrder': ids,
      };
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'legacyBrushLibrary');
        return values;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final first = await BrushPreferences.load(dir);
      expect(first.favorites.toList(), [ids.last, ids.first]);
      expect(first.brushesIn(null).take(3).map((b) => b.id), ids);
      first.favorites.clear();
      await first.save();
      values['libraryOrder'] = ids.reversed.toList();
      final reopened = await BrushPreferences.load(dir);
      expect(reopened.favorites, isEmpty);
      expect(reopened.brushesIn(null).take(3).map((b) => b.id), ids);
    },
  );

  test(
    'native custom brushes retain metadata, reset and deletion across reopen',
    () async {
      final dir = Directory.systemTemp.createTempSync(
        'tipstroke-native-library',
      );
      addTearDown(() => dir.deleteSync(recursive: true));
      final native = File('${dir.path}/native.json');
      final baseline = {
        ...brushes.first.package(),
        'id': 'custom-native',
        'size': 11.0,
      };
      final current = {
        ...baseline,
        'size': 38.0,
        'name': 'My nib',
        'author': 'Artist',
      };
      final nativeJson = jsonEncode([
        {...current, 'ownsDefault': true, 'resetPreset': baseline},
      ]);
      native.writeAsStringSync(nativeJson);
      const channel = MethodChannel('dev.tipstroke/media');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        channel,
        (call) async => {'path': native.path},
      );
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      final imported = await BrushPreferences.load(dir);
      final tip = imported.brushesIn('/custom').single;
      expect(tip.size, 38);
      expect(tip.name, 'My nib');
      expect(tip.source['author'], 'Artist');
      expect(imported.ownsDefault(tip), isTrue);
      await imported.save();
      final reopened = await BrushPreferences.load(dir);
      final restored = reopened.brushesIn('/custom').single;
      expect(restored.size, 38);
      restored.reset();
      expect(restored.size, 11);
      expect(reopened.deleteCustom(restored.id), isTrue);
      await reopened.save();
      expect((await BrushPreferences.load(dir)).custom, isEmpty);
      expect(native.readAsStringSync(), nativeJson);
    },
  );

  test(
    'native category membership, visibility and order survive reopening',
    () async {
      final dir = Directory.systemTemp.createTempSync(
        'tipstroke-native-groups',
      );
      addTearDown(() => dir.deleteSync(recursive: true));
      const channel = MethodChannel('dev.tipstroke/media');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        channel,
        (call) async => {
          'categories': jsonEncode([
            {
              'name': 'Inking',
              'tips': ['ink-v1'],
            },
            {
              'name': 'Study',
              'tips': ['pencil-v1'],
              'showInDock': false,
            },
          ]),
          'defaultGroupsAdded': true,
        },
      );
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final prefs = await BrushPreferences.load(dir);
      expect(prefs.categories.keys.take(2), ['Inking', 'Study']);
      expect(prefs.dockCategories.first, 'Inking');
      expect(prefs.dockCategories, isNot(contains('Study')));
      prefs.renameCategory('Study', 'Graphite');
      expect(prefs.hiddenDockCategories, contains('Graphite'));
      prefs.moveCategory('Graphite', -1);
      await prefs.save();
      final restored = await BrushPreferences.load(dir);
      expect(restored.categories.keys.take(2), ['Graphite', 'Inking']);
      expect(restored.dockCategories.first, 'Inking');
      expect(restored.dockCategories, isNot(contains('Graphite')));
      expect(
        restored
            .brushesIn(BrushPreferences.categorySection('Graphite'))
            .single
            .id,
        'pencil-v1',
      );
    },
  );

  test(
    'native pins reserve assigned tips before resolving empty shortcuts',
    () async {
      final dir = Directory.systemTemp.createTempSync('tipstroke-native-pins');
      addTearDown(() => dir.deleteSync(recursive: true));
      const channel = MethodChannel('dev.tipstroke/media');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final initial = brushes.take(8).map((b) => b.id).toList();
      final dock = [
        [null, initial[1], initial[0]],
        for (final id in initial.skip(1)) [id],
      ];
      messenger.setMockMethodCallHandler(
        channel,
        (call) async => {'dock': jsonEncode(dock)},
      );
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final prefs = await BrushPreferences.load(dir);
      expect(prefs.pinnedTips.map((b) => b.id), initial);
      final replacement = prefs.create('Layout nib', brushes.first);
      prefs.assignPin(7, replacement.id);
      await prefs.save();
      final reopened = await BrushPreferences.load(dir);
      expect(reopened.pinnedTips.last.id, replacement.id);
      reopened.deleteCustom(replacement.id);
      expect(reopened.pinnedTips.map((b) => b.id), initial);
    },
  );

  test(
    'native brush tuning preserves pen and eraser curves independently',
    () async {
      final directory = Directory.systemTemp.createTempSync('tipstroke-tuning');
      addTearDown(() => directory.deleteSync(recursive: true));
      final ink = brushes.singleWhere((b) => b.id == 'ink-v1').package();
      final native = <String, dynamic>{
        'penId': 'ink-v1',
        'eraserId': 'ink-v1',
        'penPackages': {
          'ink-v1': jsonEncode({...ink, 'size': 39}),
        },
        'eraserPackages': {
          'ink-v1': jsonEncode({...ink, 'size': 91, 'opacity': .45}),
        },
      };
      const channel = MethodChannel('dev.tipstroke/media');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async => native);
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final apple = await BrushPreferences.load(directory);
      expect(apple.penTip!.size, 39);
      expect(apple.eraserTip!.size, 91);
      expect(apple.eraserTip!.opacity, .45);

      native.remove('penPackages');
      native.remove('eraserPackages');
      native['androidTuning'] = {
        'size_unit': 'SCREEN_DP',
        'brush_ink-v1_size': 74.0,
        'brush_ink-v1_pressure_size': false,
        'brush_ink-v1_pressure_opacity_start': .32,
        'brush_ink-v1_speed_taper': false,
        'eraser_size': 23,
        'eraser_opacity': .7,
        'brush_pencil-v1_pencil_tilt_mode': 'GRADUAL',
        'brush_pencil-v1_pencil_grain': .23,
      };
      final android = await BrushPreferences.load(directory);
      expect(android.penTip!.size, 74);
      expect(android.penTip!.minWidth, 1);
      expect(android.penTip!.minOpacity, .32);
      expect(android.penTip!.speedTaper, 0);
      final pencil = android.brushes.singleWhere((b) => b.id == 'pencil-v1');
      expect(pencil.gradualTilt, isTrue);
      expect(pencil.pencilGrain, .23);
      expect(android.eraserTip!.size, 23);
      expect(android.eraserTip!.opacity, .7);
      expect(android.tips.useScreenSize, isTrue);
      android.penTip!.size = 19;
      android.eraserId = null;
      android.tips.useScreenSize = false;
      await android.save();
      final reopened = await BrushPreferences.load(directory);
      expect(reopened.penTip!.size, 19);
      expect(reopened.eraserId, isNull);
      expect(reopened.tips.useScreenSize, isFalse);
    },
  );

  test('graphite Ink repeats the native coverage texture every 48 pixels', () {
    final ink = brush('jetpack-graphite-v1')
      ..opacity = 1
      ..flow = 1
      ..minOpacity = 1
      ..minWidth = 1;
    final doc = Sketch(width: 192, height: 160)
      ..tool = DrawingTool.pen
      ..libraryBrush = ink
      ..size = 32;
    for (final x in [80, 128]) {
      doc.start(Offset(x + .5, 80.5), 1, 0, 0);
      doc.finish();
      expect(
        [for (var dx = -3; dx <= 3; dx++) doc.read(x + dx, 80) >>> 24],
        [75, 213, 85, 134, 90, 152, 106],
      );
    }
  });

  test(
    'portable Pencil samples the original paper for upright and side contact',
    () {
      final pencil = brush('pencil-v1')
        ..opacity = .5
        ..flow = 1
        ..shadeOpacity = 1
        ..pencilGrain = 1;
      // Original Graphite.grain, the permanent renderer's .38 scale,
      // quantized contact alpha, and upright/fully tilted valley masks.
      for (final (tilt, expected) in [
        (0.0, [124, 122, 125, 122, 122, 119, 119]),
        (1.3, [107, 94, 113, 94, 96, 73, 79]),
      ]) {
        final doc = Sketch(width: 160, height: 160)
          ..tool = DrawingTool.pen
          ..libraryBrush = pencil
          ..size = 128;
        doc.start(const Offset(80.5, 80.5), 1, tilt, 0);
        doc.finish();
        expect([
          for (var x = 77; x <= 83; x++) doc.read(x, 80) >>> 24,
        ], expected);
      }
    },
  );
  test(
    'Pencil contact follows point size, side contact and graphite grain',
    () {
      final pencil = brush('pencil-v1');
      Sketch dot(double point, double tilt, double grain) {
        pencil.pointSize = point;
        pencil.pencilGrain = grain;
        final page = Sketch(width: 160, height: 160)
          ..tool = DrawingTool.pen
          ..libraryBrush = pencil
          ..size = 48;
        page.start(const Offset(80.5, 80.5), 1, tilt, 0);
        page.finish();
        return page;
      }

      int covered(Sketch page, {required bool horizontal}) => List.generate(
        160,
        (v) => horizontal ? page.read(v, 80) : page.read(80, v),
      ).where((v) => v >>> 24 > 0).length;
      final fine = dot(.5, 0, 1), broad = dot(2, 0, 1);
      expect(covered(fine, horizontal: true), inInclusiveRange(3, 6));
      expect(covered(broad, horizontal: true), inInclusiveRange(15, 19));
      final side = dot(1, 1.3, 1), smooth = dot(1, 1.3, 0);
      final width = covered(side, horizontal: true);
      expect(width, inInclusiveRange(80, 92));
      expect(covered(side, horizontal: false), inInclusiveRange(50, 62));
      expect(covered(smooth, horizontal: true), width);
      int alpha(Sketch page) => List.generate(
        21,
        (i) => page.read(70 + i, 80) >>> 24,
      ).reduce((a, b) => a + b);
      expect(alpha(smooth), greaterThan(alpha(side)));
      final tiny = Sketch(width: 32, height: 32)
        ..tool = DrawingTool.pen
        ..libraryBrush = pencil
        ..size = 2;
      tiny.start(const Offset(12, 12), 1, 0, 0);
      tiny.finish();
      expect(tiny.read(12, 12) >>> 24, inInclusiveRange(1, 100));
      final imported = LibraryBrush.fromPackage(pencil.package());
      expect(imported.pencilGrain, 0);
      pencil.pointSize = 1.6;
      imported.restore(pencil.preferences());
      expect(imported.pointSize, 1.6);
      pencil.pointSize = .5;
      final line = Sketch(width: 160, height: 64)
        ..tool = DrawingTool.pen
        ..libraryBrush = pencil
        ..size = 64;
      line.start(const Offset(10.5, 32.5), .1, 0, 0);
      line.extend(const Offset(150.5, 32.5), .1, 0, 0);
      line.finish();
      for (int x = 11; x < 150; x++) {
        expect(line.read(x, 32) >>> 24, greaterThan(0), reason: 'Gap at x=$x');
      }
    },
  );
  test(
    'edited pressure exponents control marks and survive save and exchange',
    () async {
      final dir = Directory.systemTemp.createTempSync('tip-pressure-curve');
      addTearDown(() => dir.deleteSync(recursive: true));
      final prefs = BrushPreferences(File('${dir.path}/brushes.json'), brushes);
      final ink = brush('ink-v1')
        ..minWidth = .2
        ..minOpacity = .2
        ..widthExponent = 2
        ..opacityExponent = .5;
      expect(ink.widthAt(.25), closeTo(.25, 1e-8));
      expect(ink.opacityAt(.25), closeTo(.6 * ink.opacity, 1e-8));
      final packed = LibraryBrush.fromPackage(ink.package());
      await prefs.save();
      final reopened = (await BrushPreferences.load(
        dir,
      )).brushes.firstWhere((b) => b.id == ink.id);
      for (final tip in [packed, reopened]) {
        expect(tip.widthAt(.25), ink.widthAt(.25));
        expect(tip.opacityAt(.25), ink.opacityAt(.25));
      }
    },
  );
  test(
    'the library previews draw pressure samples for every stock tip',
    () async {
      for (final brush in brushes) {
        final rgba = await renderBrushSample(brush);
        expect(rgba.length, 216 * 60 * 4, reason: brush.name);
        var painted = 0;
        for (var i = 3; i < rgba.length; i += 4) {
          if (rgba[i] > 0) painted++;
        }
        expect(painted, greaterThan(0), reason: brush.name);
      }
    },
  );
  test(
    'deleting a custom tip restores its pin and clears library references',
    () async {
      final dir = Directory.systemTemp.createTempSync('brush-delete');
      addTearDown(() => dir.deleteSync(recursive: true));
      final prefs = BrushPreferences(File('${dir.path}/brushes.json'), brushes);
      final original = prefs.pinnedTips.first;
      final copy = prefs.create('Imported nib', original);
      expect(prefs.assignPin(0, copy.id), isTrue);
      prefs.penId = prefs.eraserId = copy.id;
      expect(prefs.eraserTip?.id, copy.id);
      prefs.favorites.add(copy.id);
      prefs.category('Sketching');
      prefs.categories['Sketching']!.add(copy.id);
      prefs.moveInShelf(null, copy.id, original.id);
      expect(prefs.deleteCustom(original.id), isFalse);
      expect(prefs.deleteCustom(copy.id), isTrue);
      expect(prefs.pinnedTips.first.id, original.id);
      await prefs.save();
      final reopened = await BrushPreferences.load(dir);
      expect(reopened.penTip, isNull);
      expect(reopened.eraserTip, isNull);
      expect(reopened.pinnedTips.first.id, original.id);
      expect(reopened.favorites, isNot(contains(copy.id)));
      expect(reopened.categories['Sketching'], isEmpty);
      expect(reopened.brushes.any((b) => b.id == copy.id), isFalse);
    },
  );
  for (final drag in [false, true]) {
    test(
      'reordering a pin retains its previous tip after reopen (drag=$drag)',
      () async {
        final directory = Directory.systemTemp.createTempSync(
          'tipstroke-pin-history',
        );
        addTearDown(() => directory.deleteSync(recursive: true));
        final prefs = BrushPreferences(
          File('${directory.path}/brushes.json'),
          brushes,
        );
        final previous = prefs.create('Previous tip', brushes.first);
        final current = prefs.create('Current tip', brushes.first);
        prefs.assignPin(0, previous.id);
        prefs.assignPin(0, current.id);
        final to = drag ? 3 : 1;
        final moved = drag
            ? prefs.moveInShelf('/pins', current.id, prefs.pinnedTips[to].id)
            : prefs.movePin(current.id, 1);
        expect(moved, isTrue);
        await prefs.save();
        final reopened = await BrushPreferences.load(directory);
        expect(reopened.pinnedTips[to].id, current.id);
        expect(reopened.deleteCustom(current.id), isTrue);
        expect(reopened.pinnedTips[to].id, previous.id);
      },
    );
  }

  test(
    'all 200 native custom slots remain available alongside bundled tips',
    () async {
      final directory = Directory.systemTemp.createTempSync(
        'tipstroke-full-library',
      );
      addTearDown(() => directory.deleteSync(recursive: true));
      final prefs = BrushPreferences(
        File('${directory.path}/brushes.json'),
        brushes,
      );
      final base = brush('ink-v1');
      for (var i = 0; i < 200; i++) {
        prefs.create('Custom tip $i', base);
      }
      expect(() => prefs.create('Overflow', base), throwsFormatException);
      await prefs.save();
      final restored = await BrushPreferences.load(directory);
      expect(restored.custom, hasLength(200));
      expect(restored.brushesIn('/custom').last.name, 'Custom tip 199');
      expect(restored.brushesIn(null).length, greaterThan(200));
    },
  );

  test('pinning restores the last available tip in the former slot', () async {
    final directory = Directory.systemTemp.createTempSync('tipstroke-pins');
    addTearDown(() => directory.deleteSync(recursive: true));
    final prefs = BrushPreferences(
      File('${directory.path}/brushes.json'),
      brushes,
    );
    final pencil = brush('pencil-v1');
    final custom = prefs.create('Pencil copy', pencil);
    expect(prefs.assignPin(0, custom.id), true);
    expect(prefs.assignPin(1, custom.id), true);
    expect(prefs.pinnedTips[0].id, 'ink-v1');
    expect(prefs.pinnedTips[1].id, custom.id);
    expect(prefs.favorites, isEmpty);
    await prefs.save();
    final restored = await BrushPreferences.load(directory);
    expect(restored.pinnedTips[1].id, custom.id);
    expect(restored.assignPin(0, custom.id), isTrue);
    expect(restored.pinnedTips[0].id, custom.id);
    expect(restored.pinnedTips[1].id, pencil.id);
    expect(restored.movePin(custom.id, 1), isTrue);
    expect(restored.pinnedTips[1].id, custom.id);
  });
  test(
    'switch shading preserves its end angle and supports old high transitions',
    () {
      final p = brush('pencil-v1');
      final previousEnd = p.shadeEnd;
      p.calibrateTilt(.42);
      expect(p.shadeEnd, closeTo(previousEnd, 1e-9));
      p.setShadeEnd(.70);
      expect(p.shadeAt(.42), 0);
      expect(p.shadeAt(.56), closeTo(.5, 1e-9));
      expect(p.shadeAt(.70), 1);
      p.calibrateTilt(.8);
      expect(p.shadeEnd - p.shadeStart, closeTo(.035, 1e-9));
      p.shadeStart = 1.1;
      p.shadeTransition = 1.0;
      expect(p.shadeAt(1.2), 1);
      expect(
        LibraryBrush.fromPackage(p.package()).shadeAt(1.15),
        closeTo(.5, 1e-9),
      );
    },
  );
  test('Pencil tilt calibration survives preferences and brush exchange', () {
    final pencil = brush('pencil-v1');
    final defaultStart = pencil.shadeStart;
    pencil.calibrateTilt(.48);
    expect(pencil.shadeAt(.47), 0);
    expect(pencil.shadeAt(.55), greaterThan(0));
    final transferred = LibraryBrush.fromPackage(pencil.package());
    expect(transferred.shadeStart, .48);
    pencil
      ..gradualTilt = true
      ..calibrateTilt(.6);
    expect(pencil.fullShadeAngle, closeTo(.6, 1e-10));
    expect(pencil.shadeAt(.6), closeTo(1, 1e-10));
    transferred.restore(pencil.preferences());
    expect(transferred.gradualTilt, isTrue);
    expect(transferred.fullShadeAngle, closeTo(.6, 1e-10));
    transferred.reset();
    expect(transferred.shadeStart, .48);
    pencil.reset();
    expect(pencil.shadeStart, defaultStart);
  });
  test(
    'procedural grains repeat the original Kotlin BrushTip coverage tile',
    () {
      final stamp = brush('calligraphy-v1');
      // Full 64 × 64 coverage digests from BrushTip.grain on the JVM.
      const expected = {
        'LINES': [2222956545, 1358184449],
        'NOISE': [384663222, 3600443464],
        'PAPER': [2495488227, 3829700389],
      };
      for (final entry in expected.entries) {
        stamp.grainType = entry.key;
        for (final (index, depth) in [1.0, .6].indexed) {
          stamp.grainDepth = depth;
          stamp.grainScale = 64;
          var digest = 1;
          for (var y = 0; y < 64; y++) {
            for (var x = 0; x < 64; x++) {
              digest =
                  (31 * digest + (stamp.textureAt(x, y) * 255).round()) &
                  0xffffffff;
            }
          }
          expect(digest, entry.value[index], reason: '${entry.key} at $depth');
          final value = stamp.textureAt(11, 5);
          stamp.grainScale = 128;
          expect(stamp.textureAt(22, 10), value);
          expect(stamp.textureAt(-106, 138), value);
        }
      }
    },
  );
  test('line grain can follow the stamp or stay fixed across the canvas', () {
    final tip = brush('manga-lines-v1')
      ..grainType = 'LINES'
      ..grainDepth = 1
      ..grainScale = 64;
    int sample(bool onCanvas, int centerY) {
      tip.grainOnCanvas = onCanvas;
      final doc = Sketch()
        ..tool = DrawingTool.pen
        ..libraryBrush = tip
        ..size = 32;
      doc.start(Offset(80, centerY.toDouble()), 1, 0, 0);
      doc.finish();
      return doc.read(80, centerY) >>> 24;
    }

    expect(sample(false, 80), sample(false, 84));
    expect(sample(true, 80), lessThan(sample(true, 84)));
  });

  test(
    'the native preset packages cover all engines and all bundled manga masks',
    () {
      expect(brushes.length, 15);
      final stamp = brush('calligraphy-v1');
      expect(stamp.aspect, closeTo(.16, .0001));
      expect(stamp.angle, closeTo(-35 * math.pi / 180, .0001));
      expect(brush('jetpack-stamp-v1').size, 180);
      final hatch = brush('manga-hatch-v1');
      expect(hatch.textureAt(8, 0), 1);
      expect(hatch.textureAt(10, 0), 0);
      expect(hatch.textureAt(136, 128), hatch.textureAt(8, 0));
    },
  );
  test(
    'Manga opacity comes from the native mask and remains aligned across a tile boundary',
    () {
      final hatch = brush('manga-lines-v1');
      final s = Sketch()
        ..tool = DrawingTool.pen
        ..libraryBrush = hatch
        ..size = 48;
      s.start(const Offset(108, 130), 1, 0, 0);
      s.extend(const Offset(150, 130), 1, 0, 0);
      s.finish();
      for (final x in [118, 128, 135]) {
        expect(s.read(x, 128), s.color);
        expect(s.read(x, 131), 0);
      }
    },
  );
  test(
    'brush pressure, width, settings and reset reach the shared painter',
    () {
      final ink = brush('ink-v1');
      int geometry(double p) {
        final s = Sketch()
          ..tool = DrawingTool.pen
          ..libraryBrush = ink
          ..size = 40;
        s.start(const Offset(64, 64), p, 0, 0);
        s.finish();
        return s.tiles.expand((t) => t).where((v) => v != 0).length;
      }

      expect(geometry(.1), lessThan(geometry(1)));
      ink.minWidth = 1;
      expect(geometry(.1), geometry(1));
      ink.opacity = .5;
      final other = brushes.firstWhere((b) => b.id == 'ink-v1')
        ..restore(ink.preferences());
      expect(other.minWidth, 1);
      expect(other.opacity, .5);
      other.reset();
      expect(other.minWidth, closeTo(.09, .0001));
      expect(other.opacity, 1);
    },
  );
}
