import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show PointerDeviceKind;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/main.dart';
import 'package:ink_lab/selection_transform_editor.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/sketch_store.dart';

import 'support/arrange.dart';
import 'support/canvas_snapshot.dart';
import 'support/editor_document.dart';
import 'support/photo_picker.dart' show waitFor;

// Only the platform file chooser is substituted. All source parsing, painting,
// transform controls, history and saving run in the regular drawing editor.
final class _File extends PlatformFile {
  @override
  String get name => 'Ribbon.svg';

  @override
  Stream<Uint8List> readAsByteStream() async* {
    yield utf8.encode(
      '<svg viewBox="0 0 128 128">'
      '<rect x="24" y="36" width="28" height="24" fill="#d03566"/>',
    );
    yield utf8.encode(
      '<path d="M62 56 C68 30 84 72 94 40" '
      'fill="none" stroke="#327eaa" stroke-width="4"/></svg>',
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Picker extends FilePickerPlatform {
  int visits = 0;

  @override
  Future<PlatformFile?> pickFile({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    AndroidOptions androidOptions = const AndroidOptions(),
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async {
    visits++;
    return _File();
  }
}

class _Editor {
  _Editor(this.t, this.kind) : view = CanvasSnapshot(t);
  final WidgetTester t;
  final PointerDeviceKind kind;
  final CanvasSnapshot view;
  late final Sketch doc;

  Future<void> tap(Finder item) async {
    await t.tap(item, kind: kind);
    await t.pumpAndSettle();
  }

  Future<void> button(String name) => tap(find.byTooltip(name));

  Future<void> open(Size size) async {
    final prior = FilePickerPlatform.instance;
    final picker = _Picker();
    FilePickerPlatform.instance = picker;
    addTearDown(() => FilePickerPlatform.instance = prior);
    await view.open(Sketch(width: 128, height: 128));
    await t.binding.setSurfaceSize(size);
    await t.pumpAndSettle();
    doc = editorDocument(t);
    await button('Layers');
    await t.tap(find.text('Import SVG'), kind: kind);
    await waitFor(t, () => doc.layerCount == 2);
    await t.pumpAndSettle();
    expect(picker.visits, 1);
    expect(doc.vectorFrames, isNull);
    expect(doc.vectorSource(0), isNull);
    expect(doc.vectorSource(1)!.frame().marks.last.commands, contains('C'));
    expect(doc.layerPixel(1, 36, 44), 0xffd03566);
    expect(doc.undoCount, 1);
  }

  Future<void> svgOptions() async {
    await button('Layers');
    expect(find.byTooltip('SVG layer'), findsOneWidget);
    await tap(find.text(layerNumber(2)));
    expect(doc.activeLayer, 1);
    await button('Options for ${doc.layerName(1)}');
    expect(find.text('Edit paths'), findsOneWidget);
    expect(find.text('Export SVG'), findsOneWidget);
    expect(find.text('Clear layer'), findsNothing);
    expect(find.text('Merge down'), findsNothing);
  }
}

void main() {
  testWidgets(
    'mix stylus paint with SVG, transform and arrange both, undo, redo and reopen',
    (t) async {
      final editor = _Editor(t, PointerDeviceKind.mouse);
      await editor.open(const Size(1120, 810));
      final doc = editor.doc, view = editor.view;
      final before = doc.vectorSource(1)!;
      final id = doc.layerId(1),
          file = t.widget<DrawingPage>(find.byType(DrawingPage)).sketchFile!;
      await editor.button('Layers');
      await editor.tap(find.text(layerNumber(1)));
      await editor.button('Close layers');
      expect(doc.activeLayer, 0);
      final pen = await t.startGesture(
        view.screen(34, 45),
        kind: PointerDeviceKind.stylus,
      );
      for (var x = 38.0; x <= 86; x += 4) {
        await pen.moveTo(view.screen(x, 45));
        await t.pump(const Duration(milliseconds: 12));
      }
      await pen.up();
      await view.settleInk();
      expect(doc.undoCount, 2);
      final paint = Uint32List.fromList(doc.rawPaintTile(0, 0)!);
      expect(paint.any((p) => p != 0), isTrue);
      expect(doc.vectorSource(1)!.metadata, before.metadata);

      await editor.svgOptions();
      await editor.tap(find.text('Transform SVG'));
      final handle = find.byType(TransformControls);
      final tool = t.widget<TransformControls>(handle).tool;
      final center = tool.source.center;
      final drag = await t.startGesture(
        view.screen(center.dx, center.dy),
        kind: PointerDeviceKind.mouse,
      );
      await drag.moveTo(view.screen(center.dx + 12, center.dy + 10));
      await t.pump();
      await drag.up();
      await t.pump();
      expect(tool.offset.dx, closeTo(12, .01));
      expect(tool.offset.dy, closeTo(10, .01));
      await editor.button('Transform options');
      await editor.tap(find.text('Rotate right 45°'));
      expect(doc.undoCount, 2);
      final point = tool.transform.forward(const Offset(24, 36));
      await t.tap(
        find.byTooltip('Apply transform'),
        kind: PointerDeviceKind.mouse,
      );
      await waitFor(t, () => doc.undoCount == 3);
      await t.pumpAndSettle();
      final moved = doc.vectorSource(1)!;
      final corners = moved.frame().marks.first.points;
      expect((corners.first - point).distance, lessThan(.001));
      expect(
        (corners[1] - corners.first).direction,
        closeTo(math.pi / 4, .001),
      );
      expect(moved.frame().marks.last.commands, contains('C'));
      expect(doc.rawPaintTile(0, 0), orderedEquals(paint));

      // The transformed rectangle crosses the pen mark. Reordering must
      // change the visible overlap without changing either source.
      final beforeOrder = Uint32List.fromList(doc.compositeTile(0)!);
      await editor.button('Layers');
      await editor.button('Arrange layers');
      await dragRow(t, 0, 1, pastCenter: const Offset(0, 18));
      await editor.button('Save order');
      await editor.button('Close layers');
      expect(doc.layerId(0), id);
      expect(doc.undoCount, 4);
      final composite = Uint32List.fromList(doc.compositeTile(0)!);
      expect(composite, isNot(orderedEquals(beforeOrder)));
      await editor.button('Undo');
      expect(doc.layerId(1), id);
      expect(doc.compositeTile(0), orderedEquals(beforeOrder));
      expect(doc.vectorSource(1)!.metadata, moved.metadata);
      await editor.button('Undo');
      expect(doc.vectorSource(1)!.metadata, before.metadata);
      expect(doc.rawPaintTile(0, 0), orderedEquals(paint));
      await editor.button('Undo');
      expect(doc.rawPaintTile(0, 0), isNull);
      await editor.button('Undo');
      expect(doc.layerCount, 1);
      for (var i = 0; i < 4; i++) {
        await editor.button('Redo');
      }
      expect(doc.compositeTile(0), orderedEquals(composite));

      await view.close();
      final reopened = Sketch();
      expect(await t.runAsync(() => SketchStore(file).open(reopened)), isTrue);
      expect(reopened.layerCount, 2);
      expect(reopened.layerId(0), id);
      expect(reopened.vectorSource(0)!.metadata, moved.metadata);
      expect(reopened.rawPaintTile(0, 1), orderedEquals(paint));
      expect(reopened.compositeTile(0), orderedEquals(composite));
    },
  );

  testWidgets(
    'phone only commits applied path edits and honors the layer lock',
    (t) async {
      final editor = _Editor(t, PointerDeviceKind.touch);
      await editor.open(const Size(390, 844));
      final doc = editor.doc;
      final original = doc.vectorSource(1)!.metadata;
      final surface = find.byKey(const ValueKey('svg-path-surface'));

      Future<void> draftLine() async {
        await editor.svgOptions();
        await editor.tap(find.text('Edit paths'));
        await editor.button('Line');
        final area = t.getRect(surface);
        await t.dragFrom(
          area.center - const Offset(45, 0),
          const Offset(90, 20),
        );
        await t.pumpAndSettle();
        expect(doc.vectorSource(1)!.metadata, original);
        expect(doc.undoCount, 1);
      }

      await draftLine();
      await editor.button('Cancel path editing');
      expect(surface, findsNothing);
      expect(doc.vectorSource(1)!.metadata, original);
      expect(doc.undoCount, 1);

      await draftLine();
      await t.tap(find.text('Apply paths'));
      await waitFor(t, () => doc.undoCount == 2);
      await t.pumpAndSettle();
      final edited = doc.vectorSource(1)!;
      expect(edited.frame().marks, hasLength(3));
      expect(edited.frame().marks[1].commands, contains('C'));
      expect(doc.rawPaintTile(0, 0), isNull);
      await editor.button('Undo');
      expect(doc.vectorSource(1)!.metadata, original);
      await editor.button('Redo');
      expect(doc.vectorSource(1)!.metadata, edited.metadata);

      await editor.svgOptions();
      await editor.tap(find.text('Lock layer'));
      expect(doc.isUserLocked(1), isTrue);
      await editor.button('Options for ${doc.layerName(1)}');
      VoidCallback? action(String label) => t
          .widget<TextButton>(find.widgetWithText(TextButton, label))
          .onPressed;
      expect(action('Edit paths'), isNull);
      expect(action('Transform SVG'), isNull);
      expect(action('Export SVG'), isNotNull);
      await editor.button('Close layer actions');
      await editor.button('Close layers');
      await editor.view.close();
    },
  );
}
