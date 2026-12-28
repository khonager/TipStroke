import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/editor_chrome.dart';
import 'package:ink_lab/ink_progress.dart';

const _onset = Duration(milliseconds: 220);

void main() {
  testWidgets(
    'quick strokes never flash, cancellation and disposal stop the delay',
    (t) async {
      final progress = InkProgress();
      final seen = <InkProgressState?>[];
      progress.addListener(() => seen.add(progress.value));
      progress.pending(1);
      await t.pump(const Duration(milliseconds: 219));
      progress.committed(0);
      await t.pump(_onset);
      progress.pending(5);
      progress.clear();
      await t.pump(_onset);
      progress.pending(2);
      progress.dispose();
      await t.pump(_onset);
      expect(seen, isEmpty);
    },
  );

  testWidgets('contacts can join or finish during the original delay', (
    t,
  ) async {
    final progress = InkProgress();
    addTearDown(progress.dispose);
    final seen = <InkProgressState?>[];
    progress.addListener(() => seen.add(progress.value));
    progress.pending(1);
    await t.pump(const Duration(milliseconds: 180));
    progress.pending(3);
    progress.committed(2);
    await t.pump(const Duration(milliseconds: 39));
    expect(progress.value, isNull);
    await t.pump(const Duration(milliseconds: 1));
    expect(progress.value, (completed: 1, total: 3));
    progress.pending(2); // The same backlog does not rebuild anything.
    progress.pending(3);
    progress.committed(2);
    progress.pending(1); // One queued contact was cancelled.
    progress.committed(0);
    expect(seen, [
      (completed: 1, total: 3),
      (completed: 1, total: 4),
      (completed: 2, total: 4),
      (completed: 2, total: 3),
      null,
    ]);
    progress.pending(1);
    expect(progress.value, isNull);
    await t.pump(_onset);
    expect(progress.value, (completed: 0, total: 1));
    progress.clear();
    expect(progress.value, isNull);
  });

  testWidgets(
    'a build-time clear waits for the frame and cannot hide newer ink',
    (t) async {
      final progress = InkProgress();
      final seen = <InkProgressState?>[];
      progress.addListener(() => seen.add(progress.value));
      progress.pending(2);
      await t.pump(_onset);

      Future<void> duringBuild(VoidCallback action) => t.pumpWidget(
        Builder(
          builder: (_) {
            action();
            return const SizedBox.shrink();
          },
        ),
      );

      await duringBuild(() {
        progress.clear();
        expect(progress.value, (completed: 0, total: 2));
        progress.pending(3);
      });
      expect(seen, [(completed: 0, total: 2), (completed: 0, total: 3)]);
      await duringBuild(() {
        progress.clear();
        expect(progress.value, isNotNull);
      });
      expect(progress.value, isNull);
      progress.pending(1);
      await t.pump(_onset);
      await duringBuild(() {
        progress.clear();
        progress.dispose();
      });
      expect(seen.last, (completed: 0, total: 1));
      expect(t.takeException(), isNull);
    },
  );

  for (final size in const [
    Size(320, 700),
    Size(390, 844),
    Size(740, 360),
    Size(1024, 768),
  ]) {
    testWidgets(
      'processing keeps the header and Layers target in place at $size',
      (t) async {
        await t.binding.setSurfaceSize(size);
        addTearDown(() => t.binding.setSurfaceSize(null));
        final zoom = ValueNotifier(137);
        addTearDown(zoom.dispose);
        final progress = InkProgress();
        addTearDown(progress.dispose);
        int taps = 0, exportsBuilt = 0;
        final narrow = size.width < 340;
        final iconWidth = narrow || size.height < 500;
        await t.pumpWidget(
          MaterialApp(
            theme: tipStrokeTheme(),
            home: MediaQuery(
              data: MediaQueryData(
                size: size,
                textScaler: const TextScaler.linear(1.6),
              ),
              child: Scaffold(
                body: Column(
                  children: [
                    CanvasHeader(
                      title: 'Drawing',
                      layerName: '三 / 十',
                      narrowHandle: narrow,
                      exit: () {},
                      exportMenu: (_) {
                        exportsBuilt++;
                        return const Icon(Icons.ios_share);
                      },
                      colors: const SizedBox.square(dimension: 36),
                      undo: () {},
                      redo: () {},
                      openLayers: (_) => taps++,
                      more: IconButton(
                        onPressed: () {},
                        icon: const Icon(Icons.more_horiz),
                      ),
                      zoomPercent: zoom,
                      inkProgress: progress,
                    ),
                    const Spacer(),
                  ],
                ),
              ),
            ),
          ),
        );
        await t.pumpAndSettle();
        final status = find.byKey(const ValueKey('ink-progress'));
        final layers = find.byTooltip('Layers');
        final header = find.byType(CanvasHeader);
        final before = t.getRect(header), target = t.getRect(layers);
        final builds = exportsBuilt;
        expect(status, findsNothing);
        progress.pending(1);
        await t.pump(_onset);
        expect(find.text(iconWidth ? 'Ink…' : 'Processing…'), findsOneWidget);
        expect(t.getRect(header), before);
        expect(t.getRect(layers), target);
        progress.pending(4);
        await t.pump();
        expect(find.text(iconWidth ? '4 left' : '4 pending'), findsOneWidget);
        progress.committed(3);
        await t.pump();
        expect(find.text(iconWidth ? '25%' : 'Processing 25%'), findsOneWidget);
        if (size.width >= 760) expect(find.text('137%'), findsOneWidget);
        expect(t.getRect(header), before);
        expect(t.getRect(layers), target);
        expect(target.contains(t.getCenter(status)), isTrue);
        expect(exportsBuilt, builds);
        expect(
          t.getSemantics(find.bySemanticsIdentifier('editor-layers')),
          containsSemantics(
            value: 'Processing ink, 1 of 4 strokes complete',
            isButton: true,
          ),
        );
        await t.tap(layers);
        await t.pump();
        expect(taps, 1);
        progress.clear();
        await t.pumpAndSettle();
        expect(status, findsNothing);
        expect(find.text('三 / 十'), findsOneWidget);
        expect(t.getRect(header), before);
        expect(t.getRect(layers), target);
        expect(t.takeException(), isNull);
      },
    );
  }
}
