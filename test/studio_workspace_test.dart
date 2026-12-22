import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/brush_exchange.dart';
import 'package:ink_lab/brush_preferences.dart';
import 'package:ink_lab/brush_lab.dart';
import 'package:ink_lab/brush_library_panel.dart';
import 'package:ink_lab/brush_specimen.dart';
import 'package:ink_lab/editor_chrome.dart';
import 'package:ink_lab/quick_tip_adjustments.dart';

void main() {
  testWidgets('full-screen Studio keeps strokes and edits through rotation', (
    t,
  ) async {
    if (Platform.environment.containsKey('TIPSTROKE_STUDIO_CAPTURE')) {
      await t.runAsync(() async {
        final fonts = Platform.environment['FLUTTER_ROOT']!;
        for (final (family, file) in [
          ('Roboto', 'Roboto-Regular.ttf'),
          ('MaterialIcons', 'MaterialIcons-Regular.otf'),
        ]) {
          final data = File('$fonts/bin/cache/artifacts/material_fonts/$file')
              .readAsBytesSync();
          await (FontLoader(
            family,
          )..addFont(Future.value(ByteData.sublistView(data)))).load();
        }
      });
    }
    final brush = decodeBrushFile(
      File('assets/brushes/Experimental.tipbrushpack').readAsBytesSync(),
    ).brushes.singleWhere((b) => b.id == 'experimental-fire-v2');
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    t.view.physicalSize = const Size(1140, 720);
    final boundary = GlobalKey(), origin = GlobalKey();
    await t.pumpWidget(
      MaterialApp(
        theme: tipStrokeTheme(),
        builder: (_, child) => RepaintBoundary(key: boundary, child: child),
        home: Scaffold(
          body: Center(child: SizedBox.square(key: origin, dimension: 44)),
        ),
      ),
    );
    Future<void> capture(String name) async {
      final path = Platform.environment['TIPSTROKE_STUDIO_CAPTURE'];
      if (path == null) return;
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 220)),
      );
      await t.pump();
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 300)),
      );
      await t.pump();
      await t.runAsync(() async {
        final layer =
            boundary.currentContext!.findRenderObject()!
                as RenderRepaintBoundary;
        final img = await layer.toImage();
        final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
        File('$path/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
        img.dispose();
      });
    }

    final host = origin.currentContext!;
    final quick = showQuickTipAdjustments(
      host,
      anchor: host,
      brush: brush,
      color: 0xffff5110,
      changed: () {},
      selectInk: (_) {},
    );
    await t.pumpAndSettle();
    expect(find.text('Flame height'), findsOneWidget);
    expect(find.text('Sparks'), findsOneWidget);
    if (Platform.environment.containsKey('TIPSTROKE_STUDIO_CAPTURE')) {
      final image = find.descendant(
        of: find.byType(BrushSpecimen),
        matching: find.byType(RawImage),
      );
      for (var i = 0; i < 200 && t.widget<RawImage>(image).image == null; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 35)),
        );
        await t.pump();
      }
      expect(t.widget<RawImage>(image).image, isNotNull);
    }
    await capture('quick');
    await t.ensureVisible(find.text('Open Tip Studio'));
    await t.tap(find.text('Open Tip Studio'));
    await t.pumpAndSettle();
    expect(await quick, isTrue);
    final edit = tuneLibraryBrush(
      host,
      brush,
      true,
      (_) {},
      () {},
      color: 0xffff5110,
      library: BrushPreferences(File('unused'), [brush]),
    );
    await t.pumpAndSettle();
    final pad = find.byType(StudioSurface);
    expect(
      t.getSize(find.byKey(const ValueKey('tip-studio'))),
      t.view.physicalSize,
    );
    expect(t.getSize(pad).height, greaterThan(420));
    await capture('studio');
    await t.tap(find.byTooltip('Clear drawing pad'));
    await t.pump();
    await t.dragFrom(t.getCenter(pad), const Offset(120, -40));
    await t.pump();
    final padState = t.state(pad);
    await t.tap(find.byTooltip('Compare tips'));
    for (var i = 0; i < 120 && find.byType(BrushLab).evaluate().isEmpty; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await t.pump();
    }
    expect(
      t.widget<BrushLab>(find.byType(BrushLab)).tips.first.name,
      endsWith(' · Draft'),
    );
    await t.tap(find.byTooltip('Back to editing'));
    await t.pumpAndSettle();
    expect(t.state(pad), same(padState));
    for (final size in const [Size(390, 844), Size(844, 390), Size(320, 530)]) {
      t.view.physicalSize = size;
      await t.pumpAndSettle();
      expect(t.getSize(find.byKey(const ValueKey('tip-studio'))), size);
      expect(
        t.widget<StudioSurface>(pad).doc.revisions.any((value) => value > 0),
        isTrue,
      );
      if (size.width == 390) {
        await capture('studio-phone');
        await t.tap(find.byKey(const ValueKey('studio-advanced')));
        await t.pumpAndSettle();
        await t.tap(find.text('Advanced only'));
        await t.pumpAndSettle();
        await capture('studio-advanced');
        expect(find.text('Size'), findsNothing);
      }
      expect(t.takeException(), isNull);
    }
    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();
    expect(await edit, isFalse);
  });
}
