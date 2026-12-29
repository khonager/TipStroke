import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/display_rotation.dart';
import 'package:ink_lab/editor_chrome.dart';
import 'package:ink_lab/main.dart';
import 'package:ink_lab/stylus_input.dart';

import 'support/canvas_snapshot.dart';

void main() {
  testWidgets(
    'window handle stays clear during split resize and return to full screen',
    (t) async {
      final active = ValueNotifier(true);
      final turns = StreamController<int>.broadcast();
      final directory = Directory.systemTemp.createTempSync('split-header');
      addTearDown(active.dispose);
      addTearDown(turns.close);
      addTearDown(() => directory.deleteSync(recursive: true));
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(1152, 720);
      t.view.padding = const FakeViewPadding(top: 24);
      addTearDown(t.view.reset);
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      final messenger = t.binding.defaultBinaryMessenger;
      var handle = true;
      Completer<bool>? delayed;
      messenger.setMockMethodCallHandler(StylusHost.channel, (call) async {
        if (call.method != 'hasWindowHandle') return null;
        final pending = delayed;
        delayed = null;
        return pending == null ? handle : await pending.future;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(StylusHost.channel, null),
      );
      final view = CanvasSnapshot(t);
      await t.pumpWidget(
        MaterialApp(
          theme: tipStrokeTheme(),
          builder: (_, child) => EditorDisplay(
            active: active,
            rotation: turns.stream,
            child: child!,
          ),
          initialRoute: '/drawing',
          routes: {
            '/': (_) => const SizedBox.shrink(),
            '/drawing': (_) => StationaryViewport(
              child: DrawingPage(
                brushDirectory: directory,
                sketchFile: File('${directory.path}/sketch'),
              ),
            ),
          },
        ),
      );
      EditorDisplay.setAppRotation(
        t.element(find.byType(StationaryViewport).first), true,
      );
      await t.pump();
      for (var i = 0; i < 120 && view.canvas.evaluate().isEmpty; i++) {
        await view.cycle();
      }
      final header = find.byType(CanvasHeader);
      Future<void> check(
        double width,
        double height, {
        double side = 0,
        double top = 24,
        bool spans = true,
      }) async {
        t.view.physicalSize = Size(width, height);
        t.view.padding = FakeViewPadding(top: top, left: side);
        await t.pumpAndSettle();
        expect(
          t.getTopLeft(header).dy,
          closeTo(spans ? 0 : top, .01),
          reason: '$width × $height with $side inset',
        );
        final dots = Rect.fromLTWH(width / 2 - 40, 0, 80, top);
        for (final element
            in find
                .descendant(of: header, matching: find.byType(ChromeIsland))
                .evaluate()) {
          final box = t.getRect(find.byWidget(element.widget));
          expect(
            box.overlaps(dots),
            isFalse,
            reason: '$box overlaps $dots at $width × $height',
          );
        }
        for (final tooltip in ['Back', 'Layers', 'Colors', 'Canvas actions']) {
          expect(
            find.byTooltip(tooltip).hitTestable(),
            findsOneWidget,
            reason: '$tooltip at $width',
          );
        }
        expect(t.takeException(), isNull);
      }

      await check(1152, 720);
      await check(634, 800);
      for (final turn in [1, 2, 3, 0]) {
        turns.add(turn);
        await check(570, 720);
      }
      await check(418, 720);
      await check(384, 720);
      await t.tap(find.byTooltip('Canvas actions'));
      await t.pumpAndSettle();
      expect(find.text('Export artwork').hitTestable(), findsOneWidget);
      await t.tapAt(const Offset(2, 500));
      await t.pumpAndSettle();
      t.platformDispatcher.textScaleFactorTestValue = 1.5;
      await check(360, 720, side: 20);
      await check(320, 720);
      await check(720, 372);
      t.platformDispatcher.textScaleFactorTestValue = 1;
      await check(634, 800, top: 48, spans: false);
      handle = false;
      await check(635, 800, spans: false);
      handle = true;
      await messenger.handlePlatformMessage(
        StylusHost.channel.name,
        const StandardMethodCodec().encodeMethodCall(
          const MethodCall('windowModeChanged'),
        ),
        null,
      );
      await t.pumpAndSettle();
      expect(t.getTopLeft(header).dy, 0);
      final slow = delayed = Completer<bool>();
      t.view.physicalSize = const Size(720, 1152);
      await t.pump();
      await check(1152, 720);
      slow.complete(false);
      await t.pumpAndSettle();
      expect(t.getTopLeft(header).dy, 0);
      await view.close();
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );
}
