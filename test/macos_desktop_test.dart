import 'dart:io';
import 'dart:ui' show AppExitResponse, PointerDeviceKind;

import 'package:file_picker_darwin/file_picker_darwin.dart';
import 'package:file_picker_platform_interface/file_picker_platform_interface.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/editor_log.dart';
import 'package:ink_lab/export_destination.dart';
import 'package:ink_lab/gallery_store.dart';
import 'package:ink_lab/gallery_vault.dart';
import 'package:ink_lab/gesture_options.dart';
import 'package:ink_lab/gesture_panel.dart';
import 'package:ink_lab/main.dart';
import 'package:ink_lab/native_package.dart';
import 'package:ink_lab/native_package_picker.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/sketch_store.dart';
import 'package:ink_lab/tip_adjustments.dart';
import 'package:ink_lab/vault_passcode.dart';
import 'package:ink_lab/vault_passcode_prompt.dart';

import 'support/canvas_snapshot.dart';
import 'support/photo_picker.dart' show setupPicker, waitFor;

Directory _scratch() {
  final dir = Directory.systemTemp.createTempSync('tipstroke-mac-');
  addTearDown(() => dir.deleteSync(recursive: true));
  return dir;
}

void main() {
  final mac = TargetPlatformVariant.only(TargetPlatform.macOS);
  testWidgets(
    'Mac settings offer keyboard tablet buttons without mobile or drag controls',
    (t) async {
      final options = GestureOptions();
      expect(options.focusedDrawing, isFalse);
      await t.pumpWidget(const MaterialApp(home: Scaffold(body: SizedBox())));
      final context = t.element(find.byType(Scaffold));
      final settings = showGestureSettings(context, options, TipAdjustments());
      await t.pumpAndSettle();
      expect(find.text('Files and sharing'), findsNothing);
      await t.tap(find.text('Gestures and pen'));
      await t.pumpAndSettle();
      expect(find.text('Rotate in TipStroke'), findsNothing);
      expect(find.text('Focused drawing mode'), findsNothing);
      final bind = find.text('Assign tablet button');
      await t.scrollUntilVisible(
        bind,
        160,
        scrollable: find.byType(Scrollable).first,
      );
      await t.pumpAndSettle();
      await t.tap(bind);
      await t.pumpAndSettle();
      await t.sendKeyDownEvent(LogicalKeyboardKey.metaLeft, platform: 'macos');
      await t.sendKeyEvent(LogicalKeyboardKey.f9, platform: 'macos');
      await t.sendKeyUpEvent(LogicalKeyboardKey.metaLeft, platform: 'macos');
      await t.pumpAndSettle();
      expect(find.text('Cmd + F9'), findsOneWidget);
      await t.tap(
        find.descendant(
          of: find.byType(SimpleDialog),
          matching: find.text('Undo'),
        ),
      );
      await t.pumpAndSettle();
      expect((GestureOptions()..restore(options.toJson())).tabletButtons, {
        'Cmd + F9': PenShortcut.undo,
      });
      await t.tap(find.byTooltip('Close settings'));
      await t.pumpAndSettle();
      await settings;
    },
    variant: mac,
  );

  testWidgets(
    'Mac mouse stroke blocks mid-drag exit, supports shortcuts and saves on quit',
    (t) async {
      final view = CanvasSnapshot(t);
      await view.open(Sketch(width: 256, height: 256));
      final dynamic page = t.state(find.byType(DrawingPage));
      await waitFor(t, () => page.brushPrefs != null);
      final doc = view.paper.widget.doc as Sketch;
      final file = t.widget<DrawingPage>(find.byType(DrawingPage)).sketchFile!;
      page.brushPrefs.gestures.tabletButtons['Cmd + F9'] = PenShortcut.redo;
      final mouse = await t.startGesture(
        view.screen(86, 128),
        kind: PointerDeviceKind.mouse,
      );
      await mouse.moveTo(view.screen(170, 128));
      expect(await t.binding.handleRequestAppExit(), AppExitResponse.cancel);
      await mouse.up();
      await view.settleInk();
      expect(doc.canUndo, isTrue);
      await t.sendKeyDownEvent(LogicalKeyboardKey.metaLeft, platform: 'macos');
      await t.sendKeyEvent(LogicalKeyboardKey.keyZ, platform: 'macos');
      await t.pump();
      expect(doc.canRedo, isTrue);
      await t.sendKeyEvent(LogicalKeyboardKey.f9, platform: 'macos');
      await t.sendKeyUpEvent(LogicalKeyboardKey.metaLeft, platform: 'macos');
      await t.pump();
      expect(doc.canRedo, isFalse);
      AppExitResponse? response;
      final quit = t.binding.handleRequestAppExit().then((r) => response = r);
      await waitFor(t, () => response != null);
      expect(await quit, AppExitResponse.exit);
      final restored = Sketch();
      expect(await t.runAsync(() => SketchStore(file).open(restored)), isTrue);
      expect(doc.read(86, 128), isNot(0));
      expect(restored.read(86, 128), doc.read(86, 128));
      await view.close();
    },
    variant: mac,
  );

  testWidgets(
    'Mac passcode setup and local log work without a device security channel',
    (t) async {
      final dir = _scratch();
      setupPicker(dir.path);
      final calls = <String>[];
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('dev.tipstroke/media'),
        (call) async {
          calls.add(call.method);
          return null;
        },
      );
      await t.pumpWidget(
        MaterialApp(
          builder: (_, child) => VaultShield(child: child!),
          home: const Scaffold(),
        ),
      );
      final context = t.element(find.byType(Scaffold));
      final store = GalleryStore(dir);
      final request = authenticateVault(context, store);
      await waitFor(
        t,
        () => find.text('Choose vault passcode').evaluate().isNotEmpty,
      );
      await t.pumpAndSettle();
      expect(find.textContaining('no passcode reset'), findsOneWidget);
      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();
      expect(await request, isFalse);
      final shield = VaultShield.of(context)!;
      await shield.begin(store);
      await shield.finish();
      final unlock = promptVaultPasscode(context, VaultPasscode(dir));
      await t.pumpAndSettle();
      expect(find.text('Forgot passcode?'), findsNothing);
      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();
      expect(await unlock, isFalse);
      await t.runAsync(
        () => recordEditorError('Open', 'sample', StackTrace.empty),
      );
      expect(
        File('${dir.path}/editor.log').readAsStringSync(),
        contains('Open: sample'),
      );
      expect(calls, isEmpty);
    },
    variant: mac,
  );

  testWidgets(
    'Darwin picker preserves the original project and saves the exported bytes',
    (t) async {
      final dir = _scratch();
      final bytes = encodeNativePackage((
        drawing: Sketch(width: 80, height: 64).snapshotForDisk(),
        name: 'Working copy',
      ));
      // The Mac job reopens this synthetic project through Launch Services.
      const smoke = String.fromEnvironment('MAC_SMOKE_FILE');
      if (smoke.isNotEmpty) File(smoke).writeAsBytesSync(bytes, flush: true);
      final source = File('${dir.path}/Original.tipstroke')
        ..writeAsBytesSync(bytes);
      final saved = File('${dir.path}/Copy.tipstroke');
      final original = FilePickerPlatform.instance;
      final picker = FilePickerDarwin();
      FilePickerPlatform.instance = picker;
      addTearDown(() => FilePickerPlatform.instance = original);
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        picker.methodChannel,
        (call) async {
          if (call.method == 'any')
            return [
              {'path': source.path},
            ];
          expect(call.method, 'save');
          return saved.path;
        },
      );
      await t.pumpWidget(const MaterialApp(home: Scaffold()));
      final context = t.element(find.byType(Scaffold));
      final imported = <String>[];
      await t.runAsync(
        () => chooseNativePackage((_, name, sketch, _) async {
          imported.add(name);
          expect(sketch.width, 80);
        }),
      );
      expect(imported, ['Working copy']);
      expect(source.readAsBytesSync(), bytes);
      final destination = await chooseExportDestination(context, 'image/png');
      expect(destination, ExportDestination.files);
      expect(
        await t.runAsync(
          () => deliverExport(
            context,
            destination!,
            'Copy.tipstroke',
            bytes,
            'application/zip',
          ),
        ),
        isTrue,
      );
      expect(saved.readAsBytesSync(), bytes);
    },
    variant: mac,
  );
}
