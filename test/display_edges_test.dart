import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/display_edges.dart';
import 'package:ink_lab/display_rotation.dart';
import 'package:ink_lab/editor_chrome.dart';

void main() {
  const size = Size(360, 780);
  const corners = BorderRadius.only(
    topLeft: Radius.circular(28),
    topRight: Radius.circular(23),
    bottomLeft: Radius.circular(32),
    bottomRight: Radius.circular(27),
  );
  MediaQueryData display(Rect cutout) => MediaQueryData(
    size: size,
    displayCornerRadii: corners,
    displayFeatures: [
      ui.DisplayFeature(
        bounds: cutout,
        type: ui.DisplayFeatureType.cutout,
        state: ui.DisplayFeatureState.unknown,
      ),
    ],
  );

  test(
    'large and floating cutouts reserve space even without system padding',
    () {
      expect(
        CanvasHeader.topInset(display(const Rect.fromLTWH(90, 0, 180, 40))),
        40,
      );
      expect(
        CanvasHeader.topInset(display(const Rect.fromLTWH(120, 10, 120, 38))),
        48,
      );
      expect(
        CanvasHeader.topInset(display(const Rect.fromLTWH(172, 0, 16, 30))),
        0,
      );
    },
  );

  test('square displays and safe areas keep ordinary corners', () {
    for (final media in [
      const MediaQueryData(size: size),
      const MediaQueryData(
        size: size,
        displayCornerRadii: corners,
        padding: EdgeInsets.only(top: 36, bottom: 34),
      ),
    ]) {
      for (final top in [true, false]) {
        expect(DisplayEdges.from(media).fit(top: top, side: 4, vertical: 4), (
          left: 15.0,
          right: 15.0,
          extra: 0.0,
        ));
      }
    }
  });

  test(
    'outer contour clears the display arc without moving compact controls unnecessarily',
    () {
      for (final screen in [16.0, 24.0, 30.0, 36.0, 42.0, 56.0]) {
        final edges = DisplayEdges(
          BorderRadius.circular(screen),
          EdgeInsets.zero,
        );
        for (final gap in [4.0, 6.0, 10.0]) {
          final fit = edges.fit(top: true, side: gap, vertical: 4);
          final radius = fit.left;
          final dx = math.max(0.0, screen - gap - radius);
          final dy = math.max(0.0, screen - 4 - fit.extra - radius);
          if (dx > 0 && dy > 0)
            expect(
              math.sqrt(dx * dx + dy * dy) + radius,
              lessThanOrEqualTo(screen - 3 + .0001),
            );
          if (screen <= 30) expect(fit.extra, 0);
        }
      }
    },
  );

  testWidgets(
    'camera split retains target size and only four outside corners follow the screen',
    (t) async {
      const hole = Rect.fromLTWH(171, 0, 18, 34);
      final media = display(hole);
      await t.binding.setSurfaceSize(size);
      addTearDown(() => t.binding.setSurfaceSize(null));
      final zoom = ValueNotifier(100);
      addTearDown(zoom.dispose);
      await t.pumpWidget(
        MaterialApp(
          theme: tipStrokeTheme(),
          home: MediaQuery(
            data: media,
            child: Scaffold(
              backgroundColor: canvasDesk,
              body: Column(
                children: [
                  CanvasHeader(
                    besideCamera: CanvasHeader.canSpanCamera(media),
                    title: 'Drawing',
                    layerName: 'Layer 1',
                    exit: () {},
                    exportMenu: (_) => const Icon(Icons.ios_share),
                    openLayers: (_) {},
                    colors: const Icon(Icons.circle),
                    undo: () {},
                    redo: () {},
                    more: PopupMenuButton<int>(itemBuilder: (_) => []),
                    zoomPercent: zoom,
                  ),
                  const Spacer(),
                  const CanvasFooter(
                    brush: Icon(Icons.brush),
                    tools: SizedBox(
                      width: 48,
                      height: 48,
                      child: Icon(Icons.settings),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      final islands = find.byType(ChromeIsland);
      final shapes = t
          .widgetList<ChromeIsland>(islands)
          .map((w) => w.corners)
          .toList();
      const normal = ChromeIsland.normal;
      expect(shapes, [
        normal.copyWith(topLeft: const Radius.circular(24)),
        normal,
        normal,
        normal.copyWith(topRight: const Radius.circular(19)),
        normal.copyWith(
          bottomLeft: const Radius.circular(26),
          bottomRight: const Radius.circular(21),
        ),
      ]);
      for (var i = 0; i < 4; i++) {
        expect(t.getRect(islands.at(i)).overlaps(hole), isFalse);
      }
      expect(t.getSize(find.byType(BackButton)), const Size(40, 40));
      expect(t.getRect(islands.last).bottom, 774);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'overlay corners turn with the device while the paper stays stationary',
    (t) async {
      final active = ValueNotifier(true);
      final rotation = StreamController<int>.broadcast();
      addTearDown(active.dispose);
      addTearDown(rotation.close);
      BorderRadius? overlay, fixed;
      await t.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(size: size, displayCornerRadii: corners),
          child: EditorDisplay(
            active: active,
            rotation: rotation.stream,
            child: Builder(
              builder: (context) {
                overlay = MediaQuery.of(context).displayCornerRadii;
                return StationaryViewport(
                  child: Builder(
                    builder: (context) {
                      fixed = MediaQuery.of(context).displayCornerRadii;
                      return const SizedBox();
                    },
                  ),
                );
              },
            ),
          ),
        ),
      );
      EditorDisplay.setAppRotation(
        t.element(find.byType(StationaryViewport).first), true,
      );
      await t.pump();
      for (var turn = 0; turn < 4; turn++) {
        rotation.add(turn);
        await t.pump();
        await t.pump();
        expect(overlay!.topLeft.x, [28, 23, 27, 32][turn]);
        expect(fixed, corners);
      }
    },
  );

  test(
    'iOS preserves the full safe inset and uses an estimate only for phones with a home indicator',
    () {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      const safe = EdgeInsets.only(top: 59, bottom: 34);
      const media = MediaQueryData(
        size: size,
        padding: safe,
        viewPadding: safe,
      );
      expect(CanvasHeader.topInset(media), 59);
      final edges = DisplayEdges.from(media);
      expect(edges.fit(top: true, side: 10, vertical: 7).left, 15);
      expect(edges.fit(top: false, side: 6, vertical: 6).extra, 0);
      expect(
        DisplayEdges.from(const MediaQueryData(size: size)).radii,
        BorderRadius.zero,
      );
    },
  );
}
