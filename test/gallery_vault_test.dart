import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/gallery_page.dart';
import 'package:ink_lab/gallery_store.dart';
import 'package:ink_lab/gallery_vault.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/sketch_store.dart';

void main() {
  testWidgets(
    'vault authenticates moves and visits, relocks an open editor and restores the original project',
    (t) async {
      final support = Directory.systemTemp.createTempSync(
        'private-drawings-test',
      );
      addTearDown(() => support.deleteSync(recursive: true));
      final store = GalleryStore(Directory('${support.path}/flutter-ink-lab'));
      final p = (await t.runAsync(() async {
        await store.initialize();
        return store.create(
          'Private sketch',
          initializeDrawing: (f) =>
              SketchStore(f).save(Sketch(width: 6400, height: 64)),
        );
      }))!;
      const channel = MethodChannel('dev.tipstroke/media');
      bool allow = false, credentialUnavailable = true;
      const credentialHint = 'Set a device screen lock to use the vault.';
      final host = <bool>[];
      bool failShieldRelease = false;
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
        call,
      ) async {
        if (call.method == 'setVaultActive') {
          host.add(call.arguments as bool);
          if (call.arguments == false && failShieldRelease) {
            throw PlatformException(
              code: 'window',
              message: 'Window unavailable.',
            );
          }
          return null;
        }
        expect(call.method, 'authenticateVault');
        if (credentialUnavailable) {
          throw PlatformException(code: 'unavailable', message: credentialHint);
        }
        return allow;
      });
      addTearDown(
        () => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          channel,
          null,
        ),
      );
      await t.pumpWidget(
        MaterialApp(
          builder: (_, child) => VaultShield(child: child!),
          home: GalleryPage(
            supportDirectory: support,
            editor: (p) =>
                Scaffold(appBar: AppBar(), body: Text('Canvas for ${p.name}')),
          ),
        ),
      );
      Future<void> waitFor(bool Function() check) async {
        for (int i = 0; i < 100 && !check(); i++) {
          await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 12)),
          );
          await t.pump(const Duration(milliseconds: 50));
        }
        expect(check(), isTrue);
      }

      Future<void> advance() async {
        await t.pump();
        await t.pump(const Duration(milliseconds: 350));
        await t.pump();
      }

      final options = find.byTooltip('Options for Private sketch');
      Future<void> move() async {
        await t.tap(options);
        await advance();
        await t.tap(find.text('Move to vault'));
        await advance();
        await waitFor(
          () => find.byType(LinearProgressIndicator).evaluate().isEmpty,
        );
      }

      Future<void> pull() async {
        final point =
            t.getTopLeft(find.byType(VaultPull)) + const Offset(16, 16);
        final g = await t.startGesture(point);
        await g.moveBy(const Offset(0, 76));
        await t.pump(const Duration(milliseconds: 700));
        await g.up();
        await advance();
      }

      await waitFor(() => options.evaluate().isNotEmpty);
      await move();
      expect(find.text(credentialHint), findsOneWidget);
      expect(options, findsOneWidget);
      expect(host, isEmpty);
      credentialUnavailable = false;
      await move();
      expect(find.text(credentialHint), findsNothing);
      expect(options, findsOneWidget);
      allow = true;
      await move();
      await waitFor(
        () => options.evaluate().isEmpty && find.text('Samples').evaluate().isNotEmpty,
      );
      allow = false;
      await pull();
      await waitFor(
        () => find.byType(LinearProgressIndicator).evaluate().isEmpty,
      );
      expect(find.text('Vault'), findsNothing);
      allow = true;
      await pull();
      await waitFor(() => find.text('Private sketch').evaluate().isNotEmpty);
      expect(host, [true]);
      final cover = find.bySemanticsLabel('Open Private sketch');
      expect(cover, findsOneWidget);
      final coverSize = t.getSize(cover);
      expect(coverSize.aspectRatio, closeTo(3.2, .02));
      final center = t.getCenter(cover);
      final left = await t.startGesture(
        center - const Offset(4, 0),
        pointer: 5,
      );
      final right = await t.startGesture(
        center + const Offset(4, 0),
        pointer: 6,
      );
      await left.moveBy(const Offset(-64, 0));
      await right.moveBy(const Offset(64, 0));
      await left.up();
      await right.up();
      await advance();
      expect(find.byTooltip('Close preview'), findsOneWidget);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await t.pump();
      expect(find.byTooltip('Close preview'), findsNothing);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pump();
      await t.tap(find.text('Unlock vault'));
      await advance();
      await waitFor(
        () => find.byTooltip('Close preview').evaluate().isNotEmpty,
      );
      await t.tap(find.byTooltip('Close preview'));
      await advance();
      await t.tap(find.text('Private sketch'));
      await advance();
      expect(find.text('Canvas for Private sketch'), findsOneWidget);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await t.pump();
      expect(find.text('Canvas for Private sketch'), findsNothing);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pump();
      allow = false;
      await t.tap(find.text('Unlock vault'));
      await advance();
      expect(find.text('Canvas for Private sketch'), findsNothing);
      await waitFor(
        () => !t.state<VaultShieldState>(find.byType(VaultShield)).prompting,
      );
      allow = true;
      await t.tap(find.text('Unlock vault'));
      await advance();
      await waitFor(
        () => find.text('Canvas for Private sketch').evaluate().isNotEmpty,
      );
      await t.pageBack();
      await advance();
      await waitFor(
        () => find.byTooltip('Return to gallery').evaluate().isNotEmpty,
      );
      await t.tap(find.byTooltip('Vault passcode'));
      await advance();
      await waitFor(
        () => find.text('Choose vault passcode').evaluate().isNotEmpty,
      );
      Future<void> enter(String value, String action) async {
        await t.enterText(find.byType(TextField), value);
        await t.tap(find.widgetWithText(FilledButton, action));
        await advance();
      }

      await enter('024681', 'Continue');
      await enter('024681', 'Save');
      await waitFor(() => find.byType(TextField).evaluate().isEmpty);
      // The separate passcode must unlock even when native authentication is denied.
      allow = false;
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pump();
      await t.tap(find.text('Unlock vault'));
      await waitFor(() => find.byType(TextField).evaluate().isNotEmpty);
      await enter('333333', 'Unlock');
      await waitFor(
        () => find.text('Incorrect passcode.').evaluate().isNotEmpty,
      );
      await enter('024681', 'Unlock');
      await waitFor(
        () => find.byTooltip('Return to gallery').evaluate().isNotEmpty,
      );
      await t.tap(find.byTooltip('Return to gallery'));
      await waitFor(
        () => find.text('No drawings in the vault').evaluate().isNotEmpty,
      );
      failShieldRelease = true;
      await t.pageBack();
      await advance();
      await waitFor(() => options.evaluate().isNotEmpty);
      expect(find.text('Window unavailable.'), findsOneWidget);
      expect(
        t.state<VaultShieldState>(find.byType(VaultShield)).active,
        isFalse,
      );
      expect(host, [true, false]);
      final restored = await t.runAsync(() => store.list());
      expect(restored!.single.id, p.id);
    },
  );
}
