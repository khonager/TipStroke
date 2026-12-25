import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:ink_lab/sketch.dart';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/display_rotation.dart';
import 'package:ink_lab/brush_library_panel.dart';
import 'package:ink_lab/brush_performance.dart';
import 'package:ink_lab/brush_performance_dialog.dart';
import 'package:ink_lab/brush_performance_run.dart';
import 'package:ink_lab/brush_specimen.dart';
import 'package:ink_lab/editor_chrome.dart';
import 'package:ink_lab/main.dart';
import 'package:ink_lab/tip_group_picker.dart';
import 'package:ink_lab/timeline_panel.dart';
import 'package:ink_lab/replace_color_panel.dart';
import 'package:ink_lab/stylus_input.dart';

import 'support/canvas_snapshot.dart';

void main() {
  testWidgets(
    'tablet panels clear the dock, header and caption on every turn',
    (t) async {
      final turns = StreamController<int>.broadcast();
      final active = ValueNotifier(true);
      final directory = Directory.systemTemp.createTempSync('tablet-panels');
      addTearDown(turns.close);
      addTearDown(active.dispose);
      addTearDown(() => directory.deleteSync(recursive: true));
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(1152, 720);
      t.view.padding = const FakeViewPadding(top: 24);
      addTearDown(t.view.reset);
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      final messenger = t.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        StylusHost.channel,
        (call) async => call.method == 'hasWindowHandle' ? true : null,
      );
      addTearDown(
        () => messenger.setMockMethodCallHandler(StylusHost.channel, null),
      );
      File('${directory.path}/sketch.timeline-visible')
          .writeAsStringSync('true');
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
        t.element(find.byType(StationaryViewport).first),
        true,
      );
      await t.pump();
      final tools = find.byKey(const ValueKey('dock-tools'));
      for (var i = 0; i < 120 && view.canvas.evaluate().isEmpty; i++) {
        await view.cycle();
      }
      await t.pumpAndSettle();
      // Compare painted bounds in the fixed host, including rotated panels.
      final host = t.renderObject<RenderBox>(view.canvas);
      Rect bounds(Finder finder) {
        final box = t.renderObject<RenderBox>(finder);
        return MatrixUtils.transformRect(
          box.getTransformTo(host),
          Offset.zero & box.size,
        );
      }

      final wheel = find.byKey(const ValueKey('blend-wheel'));
      Future<void> checkPanel(Finder panel) async {
        for (final size in [const Size(1152, 720), const Size(720, 1152)]) {
          t.view.physicalSize = size;
          t.platformDispatcher.textScaleFactorTestValue = size.width == 720
              ? 1.5
              : 1;
          for (final turn in [1, 3, 2, 0]) {
            turns.add(turn);
            await t.pumpAndSettle();
            Rect screen(Finder f) {
              final b = t.renderObject<RenderBox>(f);
              return MatrixUtils.transformRect(
                b.getTransformTo(null),
                Offset.zero & b.size,
              );
            }

            final rect = screen(panel);
            expect(rect.left, greaterThanOrEqualTo(0));
            expect(rect.right, lessThanOrEqualTo(size.width));
            for (final type in [CanvasHeader, CanvasDock, TimelinePanel]) {
              if (panel == wheel) {
                expect(find.byType(type), findsNothing);
                if (type == CanvasDock) {
                  final hidden = find.byType(type, skipOffstage: false);
                  expect(hidden, findsWidgets);
                  for (var i = 0; i < hidden.evaluate().length; i++) {
                    expect(rect.overlaps(screen(hidden.at(i))), isFalse,
                        reason: 'Reserved dock space at $size, turn $turn');
                  }
                }
                continue;
              }
              expect(
                rect.overlaps(screen(find.byType(type))),
                isFalse,
                reason: '$rect overlaps $type at $size, turn $turn',
              );
            }
            expect(
              rect.overlaps(Rect.fromLTWH(size.width / 2 - 40, 0, 80, 24)),
              isFalse,
            );
          }
        }
        t.view.physicalSize = const Size(1152, 720);
        t.platformDispatcher.textScaleFactorTestValue = 1;
        await t.pumpAndSettle();
      }

      final doc = view.paper.widget.doc as Sketch;
      await t.tap(find.byTooltip('Canvas actions'));
      await t.pumpAndSettle();
      await t.ensureVisible(find.text('Brush rendering'));
      await t.tap(find.text('Brush rendering'));
      await t.pumpAndSettle();
      for (final size in [const Size(720, 1152), const Size(1152, 720)]) {
        t.view.physicalSize = size;
        t.platformDispatcher.textScaleFactorTestValue = 1.5;
        for (final turn in [1, 3, 2, 0]) {
          turns.add(turn);
          await t.pumpAndSettle();
          for (final mode in ['Live preview', 'Sliced', 'Standard']) {
            final choice = find.text(mode);
            await t.ensureVisible(choice);
            await t.pumpAndSettle();
            expect(choice.hitTestable(), findsOneWidget);
          }
          expect(t.takeException(), isNull);
        }
      }
      await t.tap(find.text('Standard'));
      t.platformDispatcher.textScaleFactorTestValue = 1;
      await t.pumpAndSettle();
      doc.addImportedTiles(0, {
        0: Uint32List(Sketch.tilePixels)..[64 * 128 + 60] = 0xffdd1122,
      });
      doc.selection = const Rect.fromLTWH(50, 54, 20, 20);
      await t.tap(find.byTooltip('Expand timeline'));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Frame actions'));
      await t.pumpAndSettle();
      await t.tap(find.text('Motion guides'));
      await t.pumpAndSettle();
      await t.tap(find.text('Move selection'));
      await t.pumpAndSettle();
      await t.tap(find.text('Record'));
      await t.pump();
      await t.tap(find.text('Stretch'));
      await t.pump();
      final stroke = await t.startGesture(
        view.screen(doc.width / 2, doc.height / 2),
      );
      await t.pump(const Duration(milliseconds: 500));
      await stroke.moveBy(const Offset(0, -12));
      await stroke.up();
      await t.tap(find.text('Stop'));
      await t.pumpAndSettle();
      final draft = doc.guides.gesture!;
      expect(draft.at(draft.duration).scaleY, greaterThan(1));
      for (final size in [const Size(1152, 720), const Size(720, 1152)]) {
        t.view.physicalSize = size;
        t.platformDispatcher.textScaleFactorTestValue = size.width == 720
            ? 1.5
            : 1;
        for (final turn in [1, 3, 2, 0]) {
          turns.add(turn);
          await t.pumpAndSettle();
          expect(doc.guides.gesture, same(draft));
          expect(find.byTooltip('Play motion').hitTestable(), findsOneWidget);
          expect(find.text('Apply').hitTestable(), findsOneWidget);
          expect(
            find.byKey(const ValueKey('project fps')).hitTestable(),
            findsOneWidget,
          );
          expect(
            bounds(find.byType(TimelinePanel))
                .overlaps(bounds(find.byType(CanvasDock))),
            isFalse,
          );
        }
      }
      await t.tap(find.byTooltip('Cancel recording'));
      await t.pumpAndSettle();
      expect(doc.frameCount, 1);
      expect(doc.selection, isNotNull);
      doc.selection = null;
      t.view.physicalSize = const Size(1152, 720);
      t.platformDispatcher.textScaleFactorTestValue = 1;
      await t.tap(find.byTooltip('Collapse timeline'));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Colors'));
      await checkPanel(find.byKey(const ValueKey('color-palette')));
      await t.tap(find.byTooltip('Close colors'));
      await t.pumpAndSettle();
      await t.tap(find.bySemanticsIdentifier('editor-layers'));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Canvas background'));
      await checkPanel(find.byKey(const ValueKey('color-palette')));
      await t.tap(find.text('Surfaces'));
      await checkPanel(find.text('Rough paper'));
      await t.tap(find.byTooltip('Close canvas background'));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Options for Layer 1'));
      await checkPanel(find.byKey(const ValueKey('layer-actions')));
      await t.tap(find.byTooltip('Close layer actions'));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Expand settings for Layer 1'));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Choose blend mode'));
      await checkPanel(wheel);
      await t.tap(find.text('Normal'));
      await t.pumpAndSettle();
      expect(wheel, findsOneWidget);
      final palette = find.byKey(const ValueKey('layers-palette'));
      expect(palette, findsOneWidget);
      expect(bounds(palette).overlaps(bounds(wheel)), isFalse);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(find.byTooltip('Choose blend mode').hitTestable(), findsOneWidget);
      await t.tap(find.byTooltip('Close layers'));
      await t.pumpAndSettle();

      await t.tap(tools);
      await t.pumpAndSettle();
      await t.tap(find.text('Clone Stamp'));
      await t.pumpAndSettle();
      await checkPanel(find.byKey(const ValueKey('clone-toolbar')));
      await t.tap(find.byTooltip('Show source preview'));
      await checkPanel(find.byKey(const ValueKey('clone-preview')));
      await t.tap(find.text('Done'));
      await t.pumpAndSettle();

      await t.tap(tools);
      await t.pumpAndSettle();
      await t.ensureVisible(find.text('Text'));
      await t.tap(find.text('Text'));
      await t.pump(const Duration(milliseconds: 350));
      for (
        var i = 0;
        i < 100 &&
            (find.text('Done').evaluate().isEmpty ||
                find.byType(LinearProgressIndicator).evaluate().isNotEmpty);
        i++
      ) {
        await view.cycle();
      }
      await checkPanel(find.byKey(const ValueKey('text-panel')));
      await t.ensureVisible(find.text('Import font'));
      await t.pumpAndSettle();
      await t.tap(find.text('Import font'));
      await checkPanel(find.byKey(const ValueKey('font-import')));
      await t.tap(find.byTooltip('Cancel import'));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Cancel text'));
      await t.pumpAndSettle();

      final slot = find.byKey(
        const ValueKey('tip-button-category:Pens & Pencils'),
      );
      for (var i = 0; i < 120 && slot.evaluate().isEmpty; i++) {
        await view.cycle();
      }
      await t.ensureVisible(slot);
      await t.pumpAndSettle();
      await t.tap(slot);
      await t.pumpAndSettle();
      if (find.byType(TipGroupPicker).evaluate().isEmpty) {
        await t.tap(slot);
        await t.pumpAndSettle();
      }
      t.view.physicalSize = const Size(634, 800);
      await t.pumpAndSettle();
      final compact = t.widget<TipGroupPicker>(find.byType(TipGroupPicker));
      expect(
        bounds(find.byType(TimelinePanel)).top -
            bounds(find.byKey(compact.panel)).bottom,
        inInclusiveRange(9, 24),
      );
      await t.tap(find.byTooltip('Open tip library'));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Show tip names'));
      await t.pumpAndSettle();
      for (final size in [const Size(1152, 720), const Size(720, 1152)]) {
        t.view.physicalSize = size;
        for (final turn in [1, 3, 2, 0]) {
          turns.add(turn);
          await t.pumpAndSettle();
          final picker = t.widget<TipGroupPicker>(find.byType(TipGroupPicker));
          final panel = bounds(find.byKey(picker.panel));
          expect(panel.overlaps(bounds(find.byType(TimelinePanel))), isFalse);
          expect(picker.groupData.names, isTrue);
          expect(
            find
                .descendant(
                  of: find.byKey(
                    const ValueKey('expanded-Pens & Pencils-pencil-v1'),
                  ),
                  matching: find.text('Pencil'),
                )
                .hitTestable(),
            findsOneWidget,
          );
          expect(panel.overlaps(bounds(find.byType(CanvasHeader))), isFalse);
          expect(panel.overlaps(bounds(find.byType(CanvasDock))), isFalse);
          expect(
            find.byTooltip('Collapse library').hitTestable(),
            findsOneWidget,
          );
        }
      }
      t.view.physicalSize = const Size(1152, 720);
      await t.pumpAndSettle();
      final data = t
          .widget<TipGroupPicker>(find.byType(TipGroupPicker))
          .groupData;
      final shelf = data.library;
      final studio = tuneLibraryBrush(
        t.element(find.byType(TipGroupPicker)),
        shelf.brushes.firstWhere((b) => b.id == 'ink-v1'),
        true,
        (_) {},
        () {},
        library: shelf,
      );
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('studio-advanced')));
      await t.pumpAndSettle();
      t.platformDispatcher.textScaleFactorTestValue = 1.5;
      for (final size in [const Size(720, 1152), const Size(1152, 720)]) {
        t.view.physicalSize = size;
        for (final turn in [1, 3, 2, 0]) {
          turns.add(turn);
          await t.pumpAndSettle();
          expect(find.text('Advanced only').hitTestable(), findsOneWidget);
          expect(find.text('Done').hitTestable(), findsOneWidget);
          expect(find.byTooltip('Edit controls').hitTestable(), findsOneWidget);
          // Studio is a full-screen route. Its underlying canvas is offstage.
          Rect painted(Finder finder) {
            final box = t.renderObject<RenderBox>(finder);
            return MatrixUtils.transformRect(
              box.getTransformTo(null),
              Offset.zero & box.size,
            );
          }

          final pad = painted(find.byType(StudioSurface));
          final controls = painted(
            find.byKey(const PageStorageKey('studio-settings')),
          );
          expect(pad.isEmpty || controls.isEmpty, isFalse);
          expect(
            pad.overlaps(controls),
            isFalse,
            reason: '$size turn $turn, pad $pad, controls $controls',
          );
          expect(t.takeException(), isNull);
        }
      }
      final testHost = tipTestHost!;
      messenger.setMockMethodCallHandler(
        testHost,
        (call) async => call.method == 'start' ? true : null,
      );
      addTearDown(() {
        messenger.setMockMethodCallHandler(testHost, null);
        tipTest.value = null;
      });
      final pending = Completer<BrushTiming>();
      final running = showBrushPerformance(
        t.element(find.byType(StudioSurface)),
        [BrushProbe.library(shelf.brushes.firstWhere((b) => b.id == 'ink-v1'))],
        measure: (_) => pending.future,
      );
      await t.pumpAndSettle();
      for (final size in [const Size(720, 1152), const Size(1152, 720)]) {
        t.view.physicalSize = size;
        for (final turn in [1, 3, 2, 0]) {
          turns.add(turn);
          await t.pumpAndSettle();
          expect(find.text('Run in background').hitTestable(), findsOneWidget);
          expect(find.text('Stop').hitTestable(), findsOneWidget);
          expect(find.byTooltip('Hide test').hitTestable(), findsOneWidget);
          expect(t.takeException(), isNull);
        }
      }
      await t.tap(find.text('Run in background'));
      await t.pumpAndSettle();
      await running;
      expect(tipTest.value!.active, isTrue);
      await t.pump(const Duration(seconds: 5));
      await t.pumpAndSettle();
      expect(find.byType(SnackBar), findsNothing);
      t.platformDispatcher.clearTextScaleFactorTestValue();
      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();
      expect(await studio, isFalse);
      await t.tap(find.byTooltip('Manage library'));
      await t.pumpAndSettle();
      expect(find.text('Test default tips'), findsNothing);
      await t.tap(find.text('Tip test · 0/6'));
      await t.pumpAndSettle();
      expect(find.byType(BrushPerformanceDialog), findsOneWidget);
      pending.complete(const BrushTiming(1, 2, 3));
      await t.pumpAndSettle();
      expect(tipTest.value!.finished, isTrue);
      expect(find.text('Copy report').hitTestable(), findsOneWidget);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Collapse library'));
      await t.pumpAndSettle();
      await t.tap(slot);
      await t.pumpAndSettle();
      await t.tap(tools);
      await t.pumpAndSettle();
      await t.ensureVisible(find.text('Replace color'));
      await t.pumpAndSettle();
      await t.tap(find.text('Replace color'));
      await t.pump();
      final preview = find.descendant(
        of: find.byType(ReplaceColorPanel),
        matching: find.byType(RawImage),
      );
      for (var i = 0; i < 120 && preview.evaluate().isEmpty; i++) {
        await view.cycle();
      }
      expect(preview, findsOneWidget);

      Future<void> check([int turn = 0]) async {
        await t.pumpAndSettle();
        expect(find.byType(CanvasDock), findsNothing);
        expect(find.byType(CanvasHeader), findsNothing);
        expect(tools, findsNothing);
        // Offstage layout keeps the original safe area through rotation.
        final dock = bounds(find.byType(CanvasDock, skipOffstage: false));
        final header = bounds(find.byType(CanvasHeader, skipOffstage: false));
        final dots = Rect.fromLTWH(
          t.view.physicalSize.width / 2 - 40,
          0,
          80,
          24,
        );
        final topGap = switch (turn) {
          1 => t.view.physicalSize.width - header.right,
          2 => t.view.physicalSize.height - header.bottom,
          3 => header.left,
          _ => header.top,
        };
        expect(topGap, closeTo(0, .01));
        final islands = <Rect>[];
        for (final element in find.byType(ChromeIsland).evaluate()) {
          final island = bounds(find.byWidget(element.widget));
          for (final other in islands) {
            expect(
              island.deflate(.01).overlaps(other),
              isFalse,
              reason: 'Editor controls overlap at $island and $other',
            );
          }
          islands.add(island);
          expect(
            island.overlaps(dots),
            isFalse,
            reason: 'Caption overlaps $island',
          );
        }
        final panels = find.descendant(
          of: find.byType(ReplaceColorPanel),
          matching: find.byType(ChromeIsland),
        );
        expect(panels, findsWidgets);
        for (final element in panels.evaluate()) {
          final rect = bounds(find.byWidget(element.widget));
          expect(
            rect.overlaps(dock),
            isFalse,
            reason: '$rect overlaps dock $dock',
          );
          expect(
            rect.overlaps(header),
            isFalse,
            reason: '$rect overlaps header $header',
          );
        }
        expect(find.byTooltip('Apply').hitTestable(), findsOneWidget);
        expect(
          find.byTooltip('Replacement settings').hitTestable(),
          findsOneWidget,
        );
      }

      await check();
      await t.tap(find.byTooltip('Replacement settings'));
      for (final size in [
        const Size(1152, 720),
        const Size(720, 1152),
        const Size(840, 600),
      ]) {
        t.view.physicalSize = size;
        t.platformDispatcher.textScaleFactorTestValue = size.width == 840
            ? 1.5
            : 1;
        for (final turn in [1, 3, 2, 0]) {
          turns.add(turn);
          await check(turn);
        }
      }
      await t.pumpWidget(const SizedBox());
    },
  );
}
