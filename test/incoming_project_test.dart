import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/gallery_page.dart';
import 'package:ink_lab/gallery_store.dart';
import 'package:ink_lab/native_package.dart';
import 'package:ink_lab/sketch.dart';

void main() {
  testWidgets('open a shared project once and defer the next until exit', (
    t,
  ) async {
    final support = Directory.systemTemp.createTempSync('incoming-test');
    addTearDown(() => support.deleteSync(recursive: true));
    final files = [
      for (final name in ['First', 'Second'])
        File('${support.path}/$name.tipstroke')..writeAsBytesSync(
          encodeNativePackage((
            drawing: Sketch(width: 32, height: 32).snapshotForDisk(),
            name: name,
          )),
        ),
    ];
    const channel = MethodChannel('test/incoming');
    final messenger = t.binding.defaultBinaryMessenger;
    var requests = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'take');
      return files[requests++].path;
    });
    await t.pumpWidget(
      MaterialApp(
        home: GalleryPage(
          supportDirectory: support,
          incomingProjects: channel,
          editor: (project) =>
              Scaffold(appBar: AppBar(title: Text(project.name))),
        ),
      ),
    );
    Future<void> waitFor(String name) async {
      for (var n = 0; n < 750 && find.text(name).evaluate().isEmpty; n++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await t.pump(const Duration(milliseconds: 50));
      }
      expect(find.text(name), findsOneWidget);
      await t.pumpAndSettle();
    }

    await waitFor('First');
    expect(files.first.existsSync(), isFalse);
    await messenger.handlePlatformMessage(
      channel.name,
      channel.codec.encodeMethodCall(const MethodCall('available')),
      null,
    );
    await t.pump();
    expect(requests, 1);
    expect(find.textContaining('Return to Drawings'), findsOneWidget);
    await t.pageBack();
    await waitFor('Second');
    expect(files.last.existsSync(), isFalse);
    expect(requests, 2);
    final store = GalleryStore(Directory('${support.path}/flutter-ink-lab'));
    expect((await t.runAsync(() => store.list()))!.length, 2);
    await t.pumpWidget(const SizedBox());
  });
}
