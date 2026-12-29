import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/brush_catalog.dart';
import 'package:ink_lab/brush_comparison.dart';
import 'package:ink_lab/brush_report_pdf.dart';
import 'package:ink_lab/brush_preferences.dart';
import 'package:ink_lab/editor_chrome.dart' show tipStrokeTheme;
import 'package:ink_lab/procreate_import.dart';
import 'package:image/image.dart' as img;
import 'package:file_picker_platform_interface/file_picker_platform_interface.dart';

import 'support/grouped_library.dart';

class _Capture extends FilePickerPlatform {
  Uint8List? bytes;
  @override
  Future<Uri?> saveFile({
    required String fileName,
    required Uint8List bytes,
    required String mimeType,
    String? dialogTitle,
    String? initialDirectory,
    Function(FilePickerStatus)? onFileSaving,
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    DarwinOptions darwinOptions = const DarwinOptions(),
    AndroidOptions androidOptions = const AndroidOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async {
    this.bytes = bytes;
    return Uri.file('/picked/$fileName');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('timing summaries preserve missing values and use nearest rank p95', () {
    expect(timingStats([])['medianUs'], isNull);
    expect(timingStats([9, 1, 3, 5])['medianUs'], 4);
    expect(timingStats(List.generate(20, (i) => i + 1))['p95Us'], 19);
  });
  test('exported pixels repeat independently of measurements', () async {
    final tip = (await convertProcreate(
      'Study.brush',
      File('test/fixtures/procreate/Emitter.brush').readAsBytesSync(),
    )).pack.brushes.single;
    final input = (index: 1, package: tip.package());
    final row = compareTip(input);
    expect(row.jpeg, compareTip(input).jpeg);
    expect(row.data['paintedPixels'], greaterThan(0));
    expect(row.data['visualSamples'], 629);
    expect(row.data['stroke']['n'], greaterThan(0));
    expect(row.data['inputBatch']['n'], 12 * row.data['stroke']['n']);
    expect(jsonEncode(row.data), isNot(contains('coverage')));
  });
  test('large outputs split without dropping previews or reports', () async {
    final dir = await Directory.systemTemp.createTemp('split-brush');
    addTearDown(() => dir.delete(recursive: true));
    await Directory('${dir.path}/tips').create();
    final report = BrushReport(dir);
    final jpg = img.encodeJpg(img.Image(width: 1, height: 1));
    for (int i = 1; i <= 6; i++) {
      await report.add((
        data: <String, dynamic>{
          'index': i,
          'name': 'sample',
          'error': 'fixture',
        },
        jpeg: jpg,
      ));
    }
    await report.flush();
    for (int i = 1; i <= 6; i++) {
      await File('${dir.path}/tips/$i.jpg').writeAsBytes(Uint8List(1000000));
    }
    await report.finish({'uiFrame': timingStats([])}, () => false);
    expect(report.bundles.length, 2);
    final names = <String>[];
    for (final file in report.bundles) {
      final bytes = await File('${dir.path}/$file').readAsBytes();
      expect(bytes.length, lessThan(comparisonLimit));
      final z = ZipDecoder().decodeBytes(bytes, verify: true);
      expect(z.findFile(BrushReport.report), isNotNull);
      names.addAll(z.files.map((f) => f.name));
    }
    expect(names.where((n) => n.startsWith('tips/')).toSet().length, 6);
    expect(names.where((n) => n.startsWith('Sheet')).length, 2);
  });
  test(
    'PDF volumes split at a bounded tip count and respect cancellation',
    () async {
      final folder = await Directory.systemTemp.createTemp('report-split');
      addTearDown(() => folder.delete(recursive: true));
      final rows = List.generate(
        61,
        (i) => <String, dynamic>{
          'index': i + 1,
          'name': 'Tip ${i + 1}',
          'error': 'Render skipped',
        },
      );
      expect(await writeBrushPdfs(folder, rows, {}, () => true), isEmpty);
      final names = await writeBrushPdfs(folder, rows, {}, () => false);
      expect(names, ['Brush report 1 of 2.pdf', 'Brush report 2 of 2.pdf']);
      for (final name in names) {
        final bytes = await File('${folder.path}/$name').readAsBytes();
        expect(bytes.length, lessThan(brushPdfLimit));
        expect(ascii.decode(bytes.take(5).toList()), '%PDF-');
      }
    },
  );
  for (final size in [
    const Size(360, 760),
    const Size(1120, 820),
    const Size(760, 360),
  ]) {
    testWidgets('compare imported group and export at $size', (t) async {
      debugDefaultTargetPlatformOverride = size.width > 800
          ? TargetPlatform.iOS
          : TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = size;
      addTearDown(t.view.reset);
      final dir = Directory.systemTemp.createTempSync('comparison-ui');
      addTearDown(() => dir.deleteSync(recursive: true));
      final prefs = BrushPreferences(
        File('${dir.path}/tips.json'),
        LibraryBrush.parse(
          File('assets/brushes/android_presets.json').readAsStringSync(),
        ),
      );
      final cv = (await t.runAsync(
        () => convertProcreate(
          'Study.brush',
          File('test/fixtures/procreate/Emitter.brush').readAsBytesSync(),
        ),
      ))!;
      final name = prefs.installCollection(cv.pack);
      final tip = prefs.brushes.firstWhere((b) => b.name == 'Emitter');
      final before = jsonEncode(tip.package());
      final previous = FilePickerPlatform.instance;
      final files = _Capture();
      FilePickerPlatform.instance = files;
      addTearDown(() => FilePickerPlatform.instance = previous);
      await t.pumpWidget(
        MaterialApp(
          theme: tipStrokeTheme(),
          builder: (_, child) => MediaQuery(
            data: MediaQueryData(
              size: size,
              textScaler: TextScaler.linear(1.35),
            ),
            child: child!,
          ),
          home: Scaffold(
            backgroundColor: size.width < 500 ? Colors.white : Colors.black,
            body: libraryMenu(
              library: prefs,
              active: tip,
              initialCategory: name,
            ),
          ),
        ),
      );
      await libraryAction(t, 'Compare brushes');
      expect(find.text('Group · $name'), findsWidgets);
      Future<void> waitFor(String label) async {
        for (int i = 0; i < 1000 && find.text(label).evaluate().isEmpty; i++) {
          await t.runAsync(
            () => Future.delayed(const Duration(milliseconds: 15)),
          );
          await t.pump(const Duration(milliseconds: 30));
        }
        expect(find.text(label), findsOneWidget);
      }

      await t.tap(find.text('Run'));
      await t.pump();
      await t.tap(find.text('Cancel'));
      await waitFor('Run');
      await t.tap(find.text('Run'));
      await waitFor('Save PDF');
      await t.pumpAndSettle();
      const sharing = MethodChannel('dev.fluttercommunity.plus/share');
      Uint8List? shared;
      String mime = 'application/pdf';
      final messenger = t.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(sharing, (call) async {
        expect(call.method, 'share');
        expect(call.arguments['originWidth'], greaterThan(0));
        expect(call.arguments['mimeTypes'], [mime]);
        shared = File((call.arguments['paths'] as List).single as String)
            .readAsBytesSync();
        return '';
      });
      addTearDown(() => messenger.setMockMethodCallHandler(sharing, null));
      const media = MethodChannel('dev.tipstroke/media');
      final android = defaultTargetPlatform == TargetPlatform.android;
      if (android) {
        var attempts = 0;
        messenger.setMockMethodCallHandler(media, (call) async {
          expect(call.method, 'saveFileFromPath');
          final args = call.arguments as Map;
          final file = File(args['path'] as String);
          expect(args['mime'], mime);
          expect(args['name'], file.uri.pathSegments.last);
          expect(args['verifyBytes'], file.lengthSync());
          expect(file.lengthSync(), greaterThan(0));
          attempts++;
          if (attempts == 1) {
            throw PlatformException(code: 'export_file', message: '0 bytes');
          }
          if (attempts == 2) return false;
          files.bytes = file.readAsBytesSync();
          return true;
        });
        addTearDown(() => messenger.setMockMethodCallHandler(media, null));
        for (final message in [
          'Could not verify the saved file. Keep this report open and try Downloads or use Share.',
          'Save cancelled. No file was saved.',
        ]) {
          await t.ensureVisible(find.text('Save PDF'));
          await t.tap(find.text('Save PDF'));
          await waitFor(message);
          await t.pumpAndSettle();
          expect(find.textContaining('Saved Brush'), findsNothing);
        }
      }
      Future<void> check(String share, String save, String type) async {
        shared = null;
        files.bytes = null;
        mime = type;
        await t.ensureVisible(find.text(share));
        await t.tap(find.text(share));
        await waitFor('Sharing cancelled.');
        await t.pumpAndSettle();
        expect(shared, isNotNull);
        await t.ensureVisible(find.text(save));
        await t.tap(find.text(save));
        for (int i = 0; i < 120 && files.bytes == null; i++) {
          await t.runAsync(
            () => Future.delayed(const Duration(milliseconds: 20)),
          );
          await t.pump(const Duration(milliseconds: 25));
        }
        await t.pumpAndSettle();
        expect(files.bytes, isNotNull);
        expect(files.bytes, shared);
        if (android) {
          expect(
            find.textContaining('verified ${shared!.length} bytes'),
            findsOneWidget,
          );
        }
      }

      Future<void> choose(String name) async {
        final menu = find.byType(DropdownButtonFormField<String>);
        await t.ensureVisible(menu);
        await t.pumpAndSettle();
        await t.tap(menu);
        await t.pumpAndSettle();
        await t.tap(find.text(name).last);
        await t.pumpAndSettle();
      }

      await check('Share report', 'Save PDF', 'application/pdf');
      expect(files.bytes!.length, lessThan(brushPdfLimit));
      expect(ascii.decode(files.bytes!.take(5).toList()), '%PDF-');
      expect(find.textContaining('Saved Brush report.pdf'), findsOneWidget);
      await choose('Brush report.txt');
      await check('Share', 'Save file', 'text/plain');
      expect(utf8.decode(files.bytes!), contains('Emitter'));
      await choose('Sheet 1.jpg');
      await check('Share', 'Save file', 'image/jpeg');
      expect(img.decodeJpg(files.bytes!)!.width, 1344);
      await choose('Brush comparison 1.zip');
      await check('Share ZIP', 'Save ZIP', 'application/zip');
      final z = ZipDecoder().decodeBytes(files.bytes!, verify: true);
      final info = jsonDecode(
        utf8.decode(z.findFile('measurements.json')!.content),
      );
      expect(info['tips'].single['name'], 'Emitter');
      expect(info['sourceChecklist'], contains('Sample-Glow.jpg'));
      expect(info['sourceChecklist'], contains('Sample-Clouds.png'));
      expect(z.findFile('Brush report.txt'), isNotNull);
      expect(img.decodeJpg(z.findFile('Sheet 1.jpg')!.content)!.width, 1344);
      expect(z.findFile('tips/1.jpg'), isNotNull);
      expect(files.bytes!.length, lessThan(comparisonLimit));
      expect(jsonEncode(tip.package()), before);
      await t.pumpAndSettle();
      expect(
        find.textContaining('Saved Brush comparison 1.zip'),
        findsOneWidget,
      );
      await t.tap(find.text('Close'));
      await t.pumpAndSettle();
      debugDefaultTargetPlatformOverride = null;
    });
  }
}
