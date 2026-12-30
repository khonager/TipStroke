import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/editor_chrome.dart';
import 'package:ink_lab/export_destination.dart';
import 'package:ink_lab/gallery_page.dart';
import 'package:ink_lab/gallery_store.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/sketch_store.dart';

import 'support/canvas_snapshot.dart';

void main() {
  for (final size in const [Size(360, 740), Size(1152, 720)]) {
    testWidgets('Save feedback leaves drawing controls usable at $size', (
      t,
    ) async {
      final view = CanvasSnapshot(t);
      await view.open(Sketch(width: 512, height: 640), theme: tipStrokeTheme());
      try {
        await t.binding.setSurfaceSize(size);
        await t.pumpAndSettle();
        final ctx = t.element(view.canvas);
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        const media = MethodChannel('dev.tipstroke/media');
        var fail = false;
        messenger.setMockMethodCallHandler(media, (call) async {
          expect(call.method, 'saveToLibrary');
          if (fail)
            throw PlatformException(
              code: 'full',
              message: 'No space available',
            );
          return null;
        });
        addTearDown(() => messenger.setMockMethodCallHandler(media, null));
        Future<bool> save() => deliverExportFile(
          ctx,
          ExportDestination.library,
          File('mock.png'),
          'mock.png',
          'image/png',
        );
        expect(await save(), isTrue);
        await t.pumpAndSettle();
        final saved = find.text('Saved to Gallery');
        expect(saved, findsOneWidget);
        final notice = t.widget<Material>(
          find.ancestor(of: saved, matching: find.byType(Material)).first,
        );
        expect(notice.color, canvasControlSurface.withAlpha(236));
        expect(notice.shape, Theme.of(ctx).dialogTheme.shape);
        expect(notice.shape, Theme.of(ctx).popupMenuTheme.shape);
        expect(notice.shape, isA<RoundedRectangleBorder>());

        // Measure the surface itself. The enclosing SnackBar also represents
        // the transparent margin, which must be clear on side-rail layouts.
        final bottom = t.getBottomLeft(find.byWidget(notice)).dy;
        final footer = find.byType(CanvasFooter);
        if (size.width > size.height) {
          expect(footer, findsNothing);
          expect(size.height - bottom, closeTo(10, 1));
        } else {
          expect(footer, findsOneWidget);
          expect(t.getTopLeft(footer).dy - bottom, closeTo(10, 1));
        }

        final bounds = t.getRect(saved);
        expect(bounds.width, greaterThan(80));
        expect(bounds.center.dx, closeTo(size.width / 2, 1));
        for (final item in find.byType(CanvasDock).evaluate()) {
          expect(
            t.getRect(find.byWidget(item.widget)).overlaps(bounds),
            isFalse,
          );
        }
        expect(t.getRect(view.canvas).contains(bounds.center), isTrue);
        await t.pump(const Duration(seconds: 3));
        await t.pumpAndSettle();
        expect(saved, findsNothing);

        fail = true;
        final failed = save();
        await t.pumpAndSettle();
        expect(find.text('Could not save to Gallery'), findsOneWidget);
        expect(find.text('No space available'), findsOneWidget);
        expect(find.text('Save to Files').hitTestable(), findsOneWidget);
        await t.tap(find.text('Cancel'));
        await t.pumpAndSettle();
        expect(await failed, isFalse);
        await t.tap(find.byTooltip('Canvas actions'));
        await t.pumpAndSettle();
        await t.ensureVisible(find.text('Clear active layer'));
        await t.pumpAndSettle();
        await t.tap(find.text('Clear active layer'));
        await t.pumpAndSettle();
        expect(find.text('Clear the active layer?'), findsOneWidget);
        await t.tap(find.text('Cancel'));
        await t.pumpAndSettle();
        expect((view.paper.widget.doc as Sketch).canUndo, isFalse);
      } finally {
        await view.close();
      }
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));
  }

  test(
    'A queued cover cannot reserve the old project ID after Trash',
    () async {
      final support = await Directory.systemTemp.createTemp('feedback-cover-');
      addTearDown(() => support.delete(recursive: true));
      final store = GalleryStore(support);
      await store.initialize();
      final project = await store.create(
        'Blue',
        initializeDrawing: (f) =>
            SketchStore(f).save(Sketch(width: 32, height: 32)),
      );
      final before = await project.sketchFile.readAsBytes();
      final moved = await store.move(project, toTrash: true);
      await SketchStore(project.sketchFile).readArtwork(Sketch());
      expect(await project.directory.exists(), isFalse);
      final restored = await store.move(moved, toTrash: false);
      expect(await restored.sketchFile.readAsBytes(), orderedEquals(before));
    },
  );

  testWidgets('Gallery Trash action can restore the original file', (t) async {
    final support = Directory.systemTemp.createTempSync('feedback-action-');
    final store = GalleryStore(Directory('${support.path}/flutter-ink-lab'));
    try {
      final project = await t.runAsync(() async {
        await store.initialize();
        return store.create('Orange');
      });
      await t.pumpWidget(
        MaterialApp(
          theme: tipStrokeTheme(),
          home: GalleryPage(
            supportDirectory: support,
            editor: (_) => const SizedBox(),
          ),
        ),
      );
      Future<void> ready(Finder target) async {
        for (
          int i = 0;
          i < 160 &&
              (target.evaluate().isEmpty ||
                  find.byType(LinearProgressIndicator).evaluate().isNotEmpty);
          i++
        ) {
          await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await t.pump(const Duration(milliseconds: 16));
        }
        await t.pumpAndSettle();
        expect(target.hitTestable(), findsOneWidget);
      }

      final options = find.byTooltip('Options for Orange');
      await ready(options);
      await t.tap(options);
      await t.pumpAndSettle();
      await t.tap(find.text('Move to Trash'));
      await ready(find.text('Undo'));
      expect(find.text('Moved Orange to Trash'), findsOneWidget);
      await t.tap(find.text('Undo'));
      await ready(options);
      final restored = (await t.runAsync(() => store.list()))!.single;
      expect(restored.id, project!.id);
    } finally {
      await t.pumpWidget(const SizedBox.shrink());
      await t.runAsync(() => support.delete(recursive: true));
    }
  });
}
