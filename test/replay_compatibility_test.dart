import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/native_import.dart';
import 'package:ink_lab/native_package.dart';
import 'package:ink_lab/native_package_picker.dart';
import 'package:ink_lab/progress_recording.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/sketch_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('failed resume can retry without losing the saved replay', () async {
    final dir = await Directory.systemTemp.createTemp('retry-progress');
    addTearDown(() => dir.delete(recursive: true));
    final doc = Sketch(width: 32, height: 32);
    final original = ProgressRecording(dir);
    await original.open(doc);
    await original.drained;
    final marker = File('${dir.path}/stopped.txt');
    const reason = 'Recording reached its encoding queue limit.';
    await marker.writeAsString(reason);
    // Block the temporary manifest, leaving the previous step readable.
    final blocker = await Directory('${dir.path}/frame-000001.json.tmp')
        .create();
    final failed = ProgressRecording(dir);
    await failed.open(doc);
    await failed.drained;
    expect(failed.stopped, isNotNull);
    expect(failed.count, 1);
    expect(await marker.readAsString(), reason);
    await blocker.delete();
    final retried = ProgressRecording(dir);
    await retried.open(doc);
    await retried.drained;
    expect(retried.stopped, isNull);
    expect(retried.count, 2);
    expect(await marker.exists(), isFalse);
  });

  for (final unlimited in [false, true]) {
    test(
      'continue old .tipstroke through two transfers (unlimited $unlimited)',
      () async {
        final temp = await Directory.systemTemp.createTemp('older-progress');
        addTearDown(() => temp.delete(recursive: true));

        Future<Sketch> importProject(File package, String name) async {
          final store = SketchStore(File('${temp.path}/$name/sketch.bin'));
          await visitNativePackage(package, (_, _, copy, _) async {
            await persistImportedMedia(copy, store.file.parent);
            await store.save(copy);
          });
          final doc = Sketch();
          await store.open(doc);
          return doc;
        }

        // 5f660d92 hit its three-step cap before the third mark. The artwork
        // contains all three marks, while the replay ends with two.
        final source = File('test/fixtures/replay-5f660d92.tipstroke');
        final doc = await importProject(source, 'first');
        final history = ProgressRecording(
          doc.progressDirectory!,
          actionLimit: 3,
        );
        await history.open(doc);
        await history.drained;
        expect(history.stopped, isNull);
        expect(history.count, 4);
        const ink = 0xffab1234;
        for (var i = 0; i < 4; i++) {
          final step = await history.frame(i);
          for (var n = 0; n < 3; n++) {
            expect(step.read(4 + 8 * n, 8), n < i ? ink : 0);
          }
        }
        await history.setUnlimited(unlimited);
        doc
          ..tool = DrawingTool.pen
          ..nib = InkNib.direct
          ..color = 0xff2255aa
          ..size = 4
          ..start(const Offset(28, 8), 1, 0, 0)
          ..finish();
        history.capture(doc);
        await history.drained;
        expect(history.stopped, isNull);
        expect(history.sampled, !unlimited);
        final file = File('${temp.path}/continued.tipstroke');
        writeNativePackages(file, [
          (name: 'Continued', drawing: doc.snapshotForDisk()),
        ]);
        final copy = await importProject(file, 'second');
        final replay = ProgressRecording(copy.progressDirectory!);
        await replay.open(copy);
        await replay.drained;
        expect(replay.count, history.count);
        expect((await replay.frame(0)).read(4, 8), 0);
        if (unlimited) {
          expect(replay.count, 5);
          expect((await replay.frame(2)).read(12, 8), ink);
        }
        final last = await replay.frame(replay.count - 1);
        expect(last.read(20, 8), ink);
        expect(last.read(28, 8), 0xff2255aa);
        replay.capture(copy);
        await replay.drained;
        expect(replay.count, history.count + 1);
        expect(replay.stopped, isNull);
      },
    );
  }
}
