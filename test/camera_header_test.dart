import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/editor_chrome.dart';

void main() {
  MediaQueryData display(Rect camera) => MediaQueryData(
    size: const Size(360, 780),
    padding: const EdgeInsets.only(top: 103 / 3),
    displayFeatures: [
      ui.DisplayFeature(
        bounds: camera,
        type: ui.DisplayFeatureType.cutout,
        state: ui.DisplayFeatureState.unknown,
      ),
    ],
  );

  test('a landscape camera must clear the open tablet rail as well', () {
    MediaQueryData tablet(double x) =>
        display(Rect.fromLTWH(x, 0, 20, 36)).copyWith(size: const Size(1024, 720));
    expect(CanvasHeader.canSpanCamera(tablet(502)), isTrue);
    expect(CanvasHeader.canSpanCamera(tablet(220)), isFalse);
    expect(CanvasHeader.canSpanCamera(tablet(875)), isFalse);
  });

  testWidgets(
    'phone controls flank the camera instead of losing the top strip',
    (t) async {
      const hole = Rect.fromLTRB(511 / 3, 0, 569 / 3, 103 / 3);
      final media = display(hole);
      expect(CanvasHeader.canSpanCamera(media), isTrue);
      expect(
        CanvasHeader.canSpanCamera(
          display(const Rect.fromLTWH(100, 0, 160, 34)),
        ),
        isFalse,
      );
      expect(
        CanvasHeader.canSpanCamera(media.copyWith(displayFeatures: [])),
        isFalse,
      );
      await t.binding.setSurfaceSize(media.size);
      addTearDown(() => t.binding.setSurfaceSize(null));
      final zoom = ValueNotifier(100);
      addTearDown(zoom.dispose);
      await t.pumpWidget(
        MaterialApp(
          theme: tipStrokeTheme(),
          home: MediaQuery(
            data: media.copyWith(textScaler: TextScaler.linear(1.5)),
            child: Scaffold(
              body: SafeArea(
                top: !CanvasHeader.canSpanCamera(media),
                child: CanvasHeader(
                  besideCamera: CanvasHeader.canSpanCamera(media),
                  title: 'Drawing',
                  layerName: 'Paint 4',
                  exit: () {},
                  exportMenu: (_) => const Icon(Icons.ios_share),
                  openLayers: (_) {},
                  colors: const Icon(Icons.circle),
                  undo: () {},
                  redo: () {},
                  more: PopupMenuButton<int>(itemBuilder: (_) => []),
                  zoomPercent: zoom,
                ),
              ),
            ),
          ),
        ),
      );
      final islands = find.byType(ChromeIsland);
      expect(islands, findsNWidgets(4));
      for (var i = 0; i < 4; i++) {
        final rect = t.getRect(islands.at(i));
        expect(rect.top, lessThan(hole.bottom));
        expect(rect.overlaps(hole), isFalse);
      }
      expect(t.takeException(), isNull);
    },
  );
}
