import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/ink_report.dart';

Map<String, dynamic> _report(int run) => {
  'version': 1,
  'summary': 'Öl · 測定 $run',
  'rows': [
    {'mode': 'sliced', 'run': run, 'firstMs': 4.3, 'complete': true},
  ],
};

void main() {
  late Directory root;
  late InkReportStore store;
  setUp(() {
    root = Directory.systemTemp.createTempSync('ink-report-test-');
    store = InkReportStore(root);
  });
  tearDown(() => root.deleteSync(recursive: true));

  test(
    'publication snapshots the report and keeps the last run across reopen',
    () async {
      expect(await store.load(), isNull);
      final other = InkReportStore(root);
      final first = store.save(_report(1));
      final report = _report(2);
      final latest = other.save(report);
      report['rows'].clear();
      expect(await store.load(), _report(2));
      await Future.wait([first, latest]);
      expect(await InkReportStore(root).load(), _report(2));
      final file = root.listSync().single as File;
      expect(file.lengthSync(), greaterThan(0));
      expect(jsonDecode(file.readAsStringSync()), _report(2));
    },
  );

  test(
    'failed staging or encoding leaves the last good run readable',
    () async {
      await store.save(_report(1));
      final file = root.listSync().single as File;
      final blocked = Directory('${file.path}.tmp')..createSync();
      await expectLater(
        store.save(_report(2)),
        throwsA(isA<FileSystemException>()),
      );
      expect(await store.load(), _report(1));
      blocked.deleteSync();
      await expectLater(store.save({'version': 1}), throwsFormatException);
      await expectLater(
        store.save(_report(3)..['value'] = double.nan),
        throwsA(isA<JsonUnsupportedObjectError>()),
      );
      expect(await store.load(), _report(1));
      await store.save(_report(4));
      expect(await store.load(), _report(4));
    },
  );

  test(
    'interrupted data, unknown versions and invalid rows are not offered',
    () async {
      await store.save(_report(1));
      final file = root.listSync().single as File;
      File('${file.path}.tmp').writeAsStringSync('');
      expect(await store.load(), _report(1));
      for (final corrupt in [
        '',
        '{',
        'null',
        '[]',
        jsonEncode(_report(1)..['version'] = 2),
        jsonEncode(_report(1)..['rows'] = [true]),
        jsonEncode(_report(1)..['summary'] = 0),
      ]) {
        await file.writeAsString(corrupt);
        expect(await store.load(), isNull);
      }
      await store.save(_report(2));
      expect(await store.load(), _report(2));
    },
  );

  const media = MethodChannel('dev.tipstroke/media');
  const sheet = MethodChannel('dev.fluttercommunity.plus/share');
  final mobile = TargetPlatformVariant({
    TargetPlatform.android,
    TargetPlatform.iOS,
  });
  testWidgets('device label is optional and does not require identifiers', (
    t,
  ) async {
    await t.pumpWidget(const SizedBox.expand());
    final context = t.element(find.byType(SizedBox));
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(media, (
      call,
    ) async {
      expect(call.method, 'diagnosticDevice');
      return 'Test tablet · OS 19 · dev (700)';
    });
    final data = await inkDevice(context);
    expect(data['device'], 'Test tablet · OS 19 · dev (700)');
    expect(data['buildMode'], 'debug');
    expect(data['cpuCount'], greaterThan(0));
    expect(data['widthPx'], t.view.physicalSize.width.round());
    expect(data['heightPx'], t.view.physicalSize.height.round());
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      media,
      (_) async => throw MissingPluginException(),
    );
    expect((await inkDevice(context))['device'], defaultTargetPlatform.name);
  }, variant: mobile);

  testWidgets(
    'Files receives a verified UTF-8 snapshot and respects cancellation',
    (t) async {
      await t.pumpWidget(const SizedBox.expand());
      final context = t.element(find.byType(SizedBox));
      bool result = true;
      bool fail = false;
      late File source;
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(media, (
        call,
      ) async {
        expect(call.method, 'saveFileFromPath');
        final args = call.arguments as Map;
        source = File(args['path'] as String);
        expect(args['name'], endsWith('.json'));
        expect(args['mime'], 'application/json');
        expect(source.lengthSync(), greaterThan(0));
        expect(jsonDecode(source.readAsStringSync()), _report(2));
        if (defaultTargetPlatform == TargetPlatform.android) {
          expect(args['verifyBytes'], source.lengthSync());
        } else {
          // iOS casts the entire arguments dictionary to [String: String].
          expect(args.values.every((v) => v is String), isTrue);
        }
        if (fail) throw PlatformException(code: 'export_file');
        return result;
      });
      await t.runAsync(() async {
        await store.save(_report(1));
        for (result in [true, false]) {
          expect(await store.export(context, _report(2), share: false), result);
          expect(source.existsSync(), isFalse);
        }
        fail = true;
        await expectLater(
          store.export(context, _report(2), share: false),
          throwsA(isA<PlatformException>()),
        );
        expect(source.existsSync(), isFalse);
        expect(await store.load(), _report(1));
      });
    },
    variant: mobile,
  );

  testWidgets('Share passes an anchored JSON file and cleans up on dismissal', (
    t,
  ) async {
    await t.pumpWidget(const SizedBox.expand());
    final context = t.element(find.byType(SizedBox));
    late File source;
    String target = '';
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(sheet, (
      call,
    ) async {
      expect(call.method, 'share');
      final args = call.arguments as Map;
      expect(args['mimeTypes'], ['application/json']);
      expect(args['originWidth'], greaterThan(0));
      expect(args['originHeight'], greaterThan(0));
      source = File((args['paths'] as List).single as String);
      expect(jsonDecode(source.readAsStringSync()), _report(1));
      return target;
    });
    await t.runAsync(() async {
      for (target in ['', 'test.share']) {
        expect(
          await store.export(context, _report(1), share: true),
          target.isNotEmpty,
        );
        expect(source.existsSync(), isFalse);
      }
    });
  }, variant: mobile);
}
