import 'dart:async';
import 'dart:io';
import 'package:archive/archive.dart';
import 'package:ink_lab/brush_catalog.dart';
import 'package:ink_lab/procreate_import.dart';
import 'package:ink_lab/imported_sources.dart';
import 'package:ink_lab/background_export.dart';
import 'package:ink_lab/brush_exchange.dart';
import 'package:ink_lab/brush_preferences.dart';
import 'support/grouped_library.dart';
import 'support/studio.dart';
import 'package:ink_lab/editor_chrome.dart' show tipStrokeTheme;
import 'package:ink_lab/gallery_export.dart';
import 'package:ink_lab/gallery_store.dart';
import 'package:ink_lab/sketch_store.dart';

import 'package:flutter/material.dart';
import 'package:file_picker_linux/file_picker_linux.dart'
    show LinuxPlatformFile;
import 'package:file_picker_platform_interface/file_picker_platform_interface.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/export_destination.dart';
import 'package:ink_lab/motion_export.dart';
import 'package:ink_lab/progress_recording.dart';
import 'package:ink_lab/progress_replay.dart';
import 'package:image/image.dart' as img;
import 'package:ink_lab/photo_import.dart';
import 'package:ink_lab/sketch.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

class _Paths extends PathProviderPlatform {
  _Paths(this.root);
  final Directory root;
  @override
  Future<String?> getApplicationSupportPath() async => root.path;
}

class _Files extends FilePickerPlatform {
  Uint8List? saved;
  FileType? picked;
  PlatformFile? nextFile;
  List<String>? extensions;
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
    picked = type;
    extensions = allowedExtensions;
    return nextFile;
  }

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
    WebOptions webOptions = const WebOptions(),
  }) async {
    saved = bytes;
    return Uri.file('/picked/$fileName');
  }
}

class _SlowRecording extends ProgressRecording {
  _SlowRecording() : super(Directory.systemTemp);
  final gate = Completer<void>();
  final frames = [
    Sketch(width: 32, height: 32),
    Sketch(width: 32, height: 32)
      ..tool = DrawingTool.pen
      ..color = 0xff000000
      ..size = 10
      ..start(const Offset(8, 8), 1, 0, 0)
      ..finish(),
  ];
  @override
  int get count => frames.length;
  @override
  int get width => 32;
  @override
  int get height => 32;
  @override
  Future<void> prepareOriginalPlayback() async {}
  @override
  Future<Sketch> frame(int index) async {
    if (index == 1) await gate.future;
    return frames[index];
  }
}

void _verifiedDocument(WidgetTester t, _Files files) {
  const media = MethodChannel('dev.tipstroke/media');
  final messenger = t.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(media, (call) async {
    expect(call.method, 'saveFileFromPath');
    final file = File(call.arguments['path'] as String);
    final bytes = file.readAsBytesSync();
    expect(call.arguments['verifyBytes'], bytes.length);
    expect(bytes, isNotEmpty);
    files.saved = bytes;
    return true;
  });
  addTearDown(() => messenger.setMockMethodCallHandler(media, null));
}

Future<void> _awaitDocument(WidgetTester t, _Files files) async {
  for (int i=0; i<150 && files.saved == null; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
    await t.pump(const Duration(milliseconds: 16));
  }
  expect(files.saved, isNotNull);
  await t.pumpAndSettle();
}

void main() {
  testWidgets(
    'private export cancellation releases the reader and deletes temporary output',
    (t) async {
      final gate = Completer<void>();
      File? output;
      var released = 0;
      await t.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => BackgroundExport.start(
                  context,
                  destination: ExportDestination.files,
                  name: 'test.gif',
                  mime: 'image/gif',
                  private: true,
                  release: () async {
                    released++;
                  },
                  write: (file, progress) async {
                    file.writeAsBytesSync([1, 2, 3]);
                    output = file;
                    await gate.future;
                    progress(1, 1);
                  },
                ),
                child: const Text('Start'),
              ),
            ),
          ),
        ),
      );
      await t.tap(find.text('Start'));
      Future<void> waitUntil(bool Function() check) async {
        for (var i = 0; i < 100 && !check(); i++) {
          await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await t.pump(const Duration(milliseconds: 100));
        }
        expect(check(), isTrue);
      }

      await waitUntil(() => output != null);
      expect(find.byTooltip('Cancel export'), findsOneWidget);
      BackgroundExport.cancelPrivate();
      gate.complete();
      await waitUntil(() => !output!.parent.existsSync());
      expect(released, 1);
      expect(find.byTooltip('Cancel export'), findsNothing);
      expect(find.text('Export ready'), findsNothing);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'progress export returns to drawing and freezes the chosen steps',
    (t) async {
      final files = _Files();
      final previous = FilePickerPlatform.instance;
      FilePickerPlatform.instance = files;
      addTearDown(() => FilePickerPlatform.instance = previous);
      final recording = _SlowRecording();
      await t.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextButton(
                      onPressed: () =>
                          showDrawingProgress(context, recording, 'Test'),
                      child: const Text('Replay'),
                    ),
                    TextButton(
                      onPressed: () {
                        recording.frames.add(
                          Sketch(width: 32, height: 32)
                            ..tool = DrawingTool.pen
                            ..color = 0xff000000
                            ..size = 10
                            ..start(const Offset(24, 24), 1, 0, 0)
                            ..finish(),
                        );
                      },
                      child: const Text('Draw'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      Future<void> waitFor(String label) async {
        for (var i = 0; i < 200 && find.text(label).evaluate().isEmpty; i++) {
          await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await t.pump(const Duration(milliseconds: 100));
        }
        expect(find.text(label), findsOneWidget);
      }

      await t.tap(find.text('Replay'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 350));
      await waitFor('Export');
      await t.tap(find.byTooltip('Replay length'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      await t.tap(find.text('Custom duration…'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      await t.enterText(find.byType(TextFormField), '4');
      await t.tap(find.text('Apply'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      await t.tap(find.byTooltip('Playback speed'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      await t.tap(find.text('2×'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      expect(find.text('00:02'), findsOneWidget);
      t.widget<Slider>(find.byType(Slider)).onChanged!(1);
      await t.pump();
      await t.tap(find.text('Export'));
      await waitFor('Exporting 50%');
      await t.pump(const Duration(milliseconds: 500));
      expect(find.byType(AlertDialog), findsNothing);
      await t.tap(find.text('Draw'));
      expect(recording.count, 3);
      recording.gate.complete();
      await waitFor('Export ready');
      expect(files.saved, isNull);
      await t.tap(find.text('Save'));
      for (var i = 0; i < 100 && files.saved == null; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await t.pump(const Duration(milliseconds: 100));
      }
      final gif = img.decodeGif(files.saved!)!;
      expect(gif.numFrames, 2);
      expect(gif.frames.map((f)=>f.frameDuration).reduce((a,b)=>a+b),2000);
      expect(gif.frames.last.getPixel(8, 8).r, lessThan(80));
      expect(gif.frames.last.getPixel(24, 24).r, greaterThan(200));
      expect(t.takeException(), isNull);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.linux),
  );

  testWidgets(
    'category pack exports every member in group order',
    (tester) async {
      final dir = Directory.systemTemp.createTempSync('category-pack');
      addTearDown(() => dir.deleteSync(recursive: true));
      final brushes = LibraryBrush.parse(
        File('assets/brushes/android_presets.json').readAsStringSync(),
      );
      final prefs = BrushPreferences(File('${dir.path}/brushes.json'), brushes);
      final ids = [brushes.last.id, brushes.first.id];
      prefs.category('Studio');
      prefs.categories['Studio']!.addAll(ids);
      final files = _Files();
      final previous = FilePickerPlatform.instance;
      FilePickerPlatform.instance = files;
      addTearDown(() => FilePickerPlatform.instance = previous);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: libraryMenu(
              library: prefs,
              active: brushes.first,
              initialCategory: 'Studio',
            ),
          ),
        ),
      );
      _verifiedDocument(tester, files);
      await libraryAction(tester,'Export Studio pack');
      await _awaitDocument(tester, files);
      final pack = decodeBrushFile(files.saved!);
      expect(pack.group, 'Studio');
      expect(pack.brushes.map((brush) => brush.id), ids);
      for (
        var i = 0;
        i < 50 && find.byType(LinearProgressIndicator).evaluate().isNotEmpty;
        i++
      ) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 5)),
        );
        await tester.pump();
      }
    },
  );
  for (final size in [const Size(360, 760), const Size(1120, 820)]) {
    testWidgets('picker batches survive reopen, search and undo at $size', (
      t,
    ) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = size;
      addTearDown(t.view.reset);
      final dir = Directory.systemTemp.createTempSync('large-picker');
      addTearDown(() => dir.deleteSync(recursive: true));
      final previous = FilePickerPlatform.instance;
      final files = _Files();
      FilePickerPlatform.instance = files;
      addTearDown(() => FilePickerPlatform.instance = previous);
      var shelf = (await t.runAsync(() => BrushPreferences.load(dir)))!;
      final base = shelf.brushes.firstWhere((b) => b.id == 'ink-v1');
      final members = [
        for (var i = 0; i < 200; i++)
          LibraryBrush.fromPackage({
            ...base.package(),
            'id': 'batch-$i',
            'name': '試 Ink $i',
          }),
      ];
      final expected = <String, List<String>>{};
      Future<void> open() async {
        await t.pumpWidget(
          MaterialApp(
            key: UniqueKey(),
            home: Scaffold(
              body: libraryMenu(library: shelf, active: shelf.brushes.first),
            ),
          ),
        );
        await t.pumpAndSettle();
      }

      await open();
      var total = 0;
      for (final count in [200, 1, 199, 100, 200, 200, 100]) {
        final file = File('${dir.path}/Studio.tipbrushpack')
          ..writeAsBytesSync(
            encodeBrushFile(members.take(count).toList(), group: 'Studio'),
          );
        files.nextFile = LinuxPlatformFile.fromPath(file.path);
        await libraryAction(t, 'Import tip or pack');
        total += count;
        for (var i = 0; i < 400 && shelf.custom.length < total; i++) {
          await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await t.pump(const Duration(milliseconds: 25));
        }
        await settleWrites(t, shelf);
        await t.pumpAndSettle();
        expect(shelf.custom, hasLength(total));
        final group = expected.isEmpty
            ? 'Studio'
            : 'Studio ${expected.length + 1}';
        expected[group] = shelf.categories[group]!.toList();
        expect(expected[group], hasLength(count));
        if (const {201, 500, 1000}.contains(total)) {
          shelf = (await t.runAsync(() => BrushPreferences.load(dir)))!;
          expect(
            shelf.brushesIn('/custom').map((b) => b.id),
            expected.values.expand((row) => row),
          );
          for (final row in expected.entries) {
            expect(shelf.categories[row.key]!.toList(), row.value);
          }
          await open();
        }
      }
      await t.tap(find.byTooltip('Search tips'));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField), '試 Ink');
      await t.pumpAndSettle();
      final grid = find.byType(GridView);
      expect(
        t.widget<GridView>(grid).childrenDelegate.estimatedChildCount,
        1000,
      );
      final scroll = t.state<ScrollableState>(
        find.descendant(of: grid, matching: find.byWidgetPredicate(
          (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
        )),
      );
      scroll.position.jumpTo(scroll.position.maxScrollExtent);
      await t.pumpAndSettle();
      expect(find.text('試 Ink 99'), findsWidgets);
      final group = shelf.brushesIn(BrushPreferences.categorySection('Studio'));
      expect(
        decodeBrushFile(encodeBrushFile(group, group: 'Studio')).brushes
            .map((b) => b.id),
        expected['Studio'],
      );
      expect(
        decodeBrushFile(encodeBrushFile([group.last])).brushes.single.name,
        '試 Ink 199',
      );
      final undo = shelf.removeTips(
        group.map((b) => b.id).toSet(),
        group: 'Studio',
      );
      expect(shelf.custom, hasLength(800));
      expect(undo(), isTrue);
      expect(shelf.custom, hasLength(1000));
      expect(shelf.categories['Studio']!.toList(), expected['Studio']);
    });
  }
  testWidgets(
    'importing a named pack saves its group and tip',
    (tester) async {
      final dir = Directory.systemTemp.createTempSync('brush-pack-picker');
      addTearDown(() => dir.deleteSync(recursive: true));
      final brushes = LibraryBrush.parse(
        File('assets/brushes/android_presets.json').readAsStringSync(),
      );
      final prefs = BrushPreferences(File('${dir.path}/brushes.json'), brushes);
      final file = File('${dir.path}/Studio.tipbrushpack')
        ..writeAsBytesSync(encodeBrushFile([brushes.first], group: 'Studio'));
      final files = _Files()..nextFile = LinuxPlatformFile.fromPath(file.path);
      final previous = FilePickerPlatform.instance;
      FilePickerPlatform.instance = files;
      addTearDown(() => FilePickerPlatform.instance = previous);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: libraryMenu(library: prefs, active: brushes.last),
          ),
        ),
      );
      await libraryAction(tester,'Import tip or pack');
      for (var i = 0; i < 150; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 15)),
        );
        await tester.pump(const Duration(milliseconds: 25));
        if (prefs.categories.containsKey('Studio') &&
            find.byType(LinearProgressIndicator).evaluate().isEmpty)
          break;
      }
      await settleWrites(tester, prefs);
      final id = prefs.categories['Studio']!.single;
      expect(prefs.brushes.singleWhere((b) => b.id == id).name, brushes.first.name);
      final restored=(await tester.runAsync(() => BrushPreferences.load(dir)))!;
      expect(restored.categories['Studio'],prefs.categories['Studio']);
    },
  );
  testWidgets(
    'Add source ZIP reviews before saving and restores supplied pixels',
    (t) async {
      const size = Size(360, 760);
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = size;
      addTearDown(t.view.reset);
      final dir = Directory.systemTemp.createTempSync('source-picker');
      addTearDown(() => dir.deleteSync(recursive: true));
      final brushes = LibraryBrush.parse(
        File('assets/brushes/android_presets.json').readAsStringSync(),
      );
      final prefs = BrushPreferences(File('${dir.path}/brushes.json'), brushes);
      final source = File('test/fixtures/procreate/Vapor.brush');
      final images = File('${dir.path}/Images.zip')
        ..writeAsBytesSync(
          ZipEncoder().encodeBytes(
            Archive()..addFile(
              ArchiveFile.bytes(
                'Images/Sample-Cloud.png',
                ZipDecoder()
                    .decodeBytes(
                      File('test/fixtures/procreate/Weave.brush')
                          .readAsBytesSync(),
                    )
                    .findFile('Shape.png')!
                    .content,
              ),
            ),
          ),
        );
      final previous = FilePickerPlatform.instance;
      final files = _Files();
      FilePickerPlatform.instance = files;
      addTearDown(() => FilePickerPlatform.instance = previous);
      await t.pumpWidget(
        MaterialApp(
          theme: tipStrokeTheme(),
          builder: (_, child) => MediaQuery(
            data: MediaQueryData(
              size: size,
              textScaler: TextScaler.linear(1.4),
            ),
            child: child!,
          ),
          home: Scaffold(
            body: libraryMenu(library: prefs, active: brushes.last),
          ),
        ),
      );
      Future<void> review(String label) async {
        final match = find.textContaining(label);
        for (var i = 0; i < 300 && match.evaluate().isEmpty; i++) {
          await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 12)),
          );
          await t.pump(const Duration(milliseconds: 25));
        }
        await t.pumpAndSettle();
        expect(match, findsOneWidget);
      }

      for (final action in ['Cancel', 'Import']) {
        files.nextFile = LinuxPlatformFile.fromPath(source.absolute.path);
        await libraryAction(t, 'Import tip or pack');
        await review('Add source ZIP');
        files.nextFile = LinuxPlatformFile.fromPath(images.absolute.path);
        await t.tap(find.text('Add source ZIP'));
        await review('Source ZIP ·');
        expect(find.textContaining('1 source slot (1 file)'), findsOneWidget);
        expect(
          find.textContaining('Grain · Sample-Clouds.png'),
          findsOneWidget,
        );
        expect(prefs.custom, isEmpty);
        final remember = find.text('Remember ZIP on this device');
        await t.ensureVisible(remember);
        await t.pumpAndSettle();
        await t.tap(remember);
        await t.pumpAndSettle();
        await t.tap(find.text(action));
        await t.pumpAndSettle();
        for (var i=0;i<100 && (action=='Import'?prefs.custom.isEmpty:dir.listSync().whereType<Directory>().isNotEmpty);i++){
          await t.runAsync(()=>Future<void>.delayed(const Duration(milliseconds:10)));
          await t.pump();
        }
        expect(File('${dir.path}/local-source-library.zip').existsSync(),action=='Import');
      }
      await settleWrites(t, prefs);
      final restored = (await t.runAsync(() => BrushPreferences.load(dir)))!;
      expect(restored.custom, hasLength(1));
      final tip = restored.brushes.firstWhere(
        (b) => restored.custom.contains(b.id),
      );
      expect(sourceStatus(tip, false), 'Supplied or edited');
      await t.pumpWidget(MaterialApp(home: Scaffold(
        body:libraryMenu(library:restored,active:tip),
      )));
      files.nextFile = LinuxPlatformFile.fromPath(source.absolute.path);
      await libraryAction(t, 'Import tip or pack');
      await review('Local source library enabled');
      expect(find.textContaining('1 source slot (1 file)'), findsOneWidget);
      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();
      await libraryAction(t,'Local source library');
      await review('Remove ZIP');
      await t.tap(find.text('Remove ZIP'));
      await t.pumpAndSettle();
      await review('Source library removed');
      expect(File('${dir.path}/local-source-library.zip').existsSync(),isFalse);
      files.nextFile = LinuxPlatformFile.fromPath(source.absolute.path);
      await libraryAction(t, 'Import tip or pack');
      await review('Add source ZIP');
      expect(find.textContaining('1 source slot'), findsNothing);
      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();
      expect(sourceStatus(tip,false),'Supplied or edited');
    },
  );

  for (final (size, suffix) in [
    (const Size(360, 760), 'brush'),
    (const Size(1180, 820), 'brushset'),
    (const Size(780, 360), 'zip'),
    (const Size(820, 1120), 'paired'),
  ]) {
    testWidgets('Tip Library reviews and installs .$suffix at $size', (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = size;
      addTearDown(t.view.reset);
      final dir = Directory.systemTemp.createTempSync('procreate-picker');
      addTearDown(() => dir.deleteSync(recursive: true));
      final brushes = LibraryBrush.parse(
        File('assets/brushes/android_presets.json').readAsStringSync(),
      );
      final prefs = BrushPreferences(File('${dir.path}/brushes.json'), brushes);
      final paired=suffix=='paired';
      final source = paired?File('test/fixtures/procreate/Paired.brush'):suffix == 'zip'
          ? (File('${dir.path}/Weave.zip')..writeAsBytesSync(
              ZipEncoder().encodeBytes(Archive()..addFile(ArchiveFile.bytes(
                'Folder/Set.brushset',
                File('test/fixtures/procreate/Weave.brushset').readAsBytesSync(),
              ))),
            ))
          : File('test/fixtures/procreate/Weave.$suffix');
      final original = source.readAsBytesSync();
      final previous = FilePickerPlatform.instance;
      FilePickerPlatform.instance = _Files()
        ..nextFile = LinuxPlatformFile.fromPath(source.absolute.path);
      addTearDown(() => FilePickerPlatform.instance = previous);
      await t.pumpWidget(
        MaterialApp(
          theme: tipStrokeTheme(),
          builder: (_, child) => MediaQuery(
            data: MediaQueryData(size: size, textScaler: TextScaler.linear(1.4)),
            child: child!,
          ),
          home: Scaffold(
            backgroundColor: suffix == 'brush' ? Colors.black : Colors.white,
            body: libraryMenu(library: prefs, active: brushes.last),
          ),
        ),
      );
      for (final action in ['Cancel', 'Import']) {
        await libraryAction(t, 'Import tip or pack');
        for (var i = 0; i < 250 && find.text('Import').evaluate().isEmpty; i++) {
          await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 12)));
          await t.pump(const Duration(milliseconds: 25));
        }
        await t.pumpAndSettle();
        expect(find.text('Import from Procreate?'), findsOneWidget);
        expect(prefs.custom, isEmpty);
        await t.tap(find.text(action));
        await t.pumpAndSettle();
      }
      await settleWrites(t, prefs);
      expect(prefs.custom, hasLength(paired||suffix == 'brush' ? 1 : 2));
      final restored = (await t.runAsync(() => BrushPreferences.load(dir)))!;
      final tip = restored.brushes.singleWhere((b) => b.name == (paired?'Paired':'Weave 絹'));
      expect(restored.custom, contains(tip.id));
      if(!paired){
        if (suffix != 'brush') expect(restored.categories['Weave'], contains(tip.id));
        expect(tip.shapePixels!.first, 255);
        expect(tip.mask!.last, 255);
      }
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(body: libraryMenu(library: restored, active: tip)),
        ),
      );
      await libraryAction(t, 'Edit tip');
      await t.pumpAndSettle();
      final name = find.widgetWithText(TextFormField, 'Tip name');
      await revealStudio(t, name);
      await t.enterText(name, 'My weave');
      final preview = find.text('Library preview');
      await revealStudio(t, preview);
      await t.tap(preview);
      await t.pumpAndSettle();
      await tapStudio(t,'preview-Stamp');
      final smaller = find.byTooltip('Smaller preview');
      await revealStudio(t,smaller);
      await t.tap(smaller);
      await t.pumpAndSettle();
      if(paired){
        await tapStudio(t,'dual-brush');
        await tapStudio(t,'combineMode-Darken');
        final edit=find.text('Edit secondary stamp');
        await revealStudio(t,edit);
        await t.tap(edit);
        await t.pumpAndSettle();
        await tapStudio(t,'studio-advanced');
        await tapStudio(t,'shape-Square');
        await t.tap(find.text('Done'));
        await t.pumpAndSettle();
      }
      await t.tap(find.text('Done'));
      await t.pumpAndSettle();
      await settleWrites(t, restored);
      final edited = (await t.runAsync(() => BrushPreferences.load(dir)))!;
      final copy = edited.brushes.singleWhere((b) => b.id == tip.id);
      expect(copy.name, 'My weave');
      expect(copy.previewMode,'Stamp');
      expect(copy.previewSize,.9);
      if(paired){
        expect(copy.combineMode,19);
        expect(copy.secondary!.shape,'SQUARE');
      }
      expect(copy.shapePixels, tip.shapePixels);
      expect(copy.mask, tip.mask);
      expect(source.readAsBytesSync(), original);
    });
  }
  for (final size in [const Size(360, 760),const Size(1120,820)]) {
    testWidgets('Emitter controls and source checklist at $size', (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = size;
      addTearDown(t.view.reset);
      final dir = Directory.systemTemp.createTempSync('procreate-picker');
      addTearDown(() => dir.deleteSync(recursive: true));
      final brushes = LibraryBrush.parse(
        File('assets/brushes/android_presets.json').readAsStringSync(),
      );
      final prefs = BrushPreferences(File('${dir.path}/brushes.json'), brushes);
      final source=File('test/fixtures/procreate/Emitter.brush');
      final original = source.readAsBytesSync();
      final previous = FilePickerPlatform.instance;
      final files = _Files()
        ..nextFile = LinuxPlatformFile.fromPath(source.absolute.path);
      FilePickerPlatform.instance = files;
      addTearDown(() => FilePickerPlatform.instance = previous);
      await t.pumpWidget(
        MaterialApp(
          theme: tipStrokeTheme(),
          builder: (_, child) => MediaQuery(
            data: MediaQueryData(size: size, textScaler: TextScaler.linear(1.4)),
            child: child!,
          ),
          home: Scaffold(
            backgroundColor: size.width < 500 ? Colors.black : Colors.white,
            body: libraryMenu(library: prefs, active: brushes.last),
          ),
        ),
      );
      for (final action in ['Cancel', 'Import']) {
        await libraryAction(t, 'Import tip or pack');
        for (var i = 0; i < 250 && find.text('Import').evaluate().isEmpty; i++) {
          await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 12)));
          await t.pump(const Duration(milliseconds: 25));
        }
        await t.pumpAndSettle();
        expect(find.text('Import from Procreate?'), findsOneWidget);
        expect(prefs.custom, isEmpty);
        await t.tap(find.text(action));
        await t.pumpAndSettle();
      }
      await settleWrites(t, prefs);
      final restored = (await t.runAsync(() => BrushPreferences.load(dir)))!;
      final tip=restored.brushes.singleWhere((b)=>b.name=='Emitter');
      expect(tip.stampBlend,LayerBlendMode.add);
      expect(tip.linearEmission,isTrue);
      expect(tip.luminanceBlend,isFalse);
      await t.pumpWidget(MaterialApp(theme:tipStrokeTheme(),home:Scaffold(
          body:libraryMenu(library:restored,active:tip))));
      _verifiedDocument(t, files);
      await libraryAction(t,'Source images');
      await _awaitDocument(t, files);
      final text=String.fromCharCodes(files.saved!);
      expect(text,contains('Sources/Shapes/Sample-Glow.jpg.png'));
      expect(text,contains('Sources/Grains/Sample-Clouds.png'));
      await libraryAction(t,'Edit tip');
      await t.pumpAndSettle();
      await tapStudio(t,'studio-advanced');
      final wasWet = tip.dynamics!.wetPaint;
      await tapStudio(t,'switch-wetPaint');
      await tapStudio(t,'switch-randomStart');
      await tapStudio(t,'switch-linearEmission');
      await tapStudio(t,'switch-luminanceBlend');
      await tapStudio(t,'paintBlend-Screen');
      await t.tap(find.text('Done'));
      await t.pumpAndSettle();
      await settleWrites(t,restored);
      final edited = (await t.runAsync(() => BrushPreferences.load(dir)))!;
      final copy = edited.brushes.singleWhere((b) => b.id == tip.id);
      expect(copy.stampBlend,LayerBlendMode.screen);
      expect(copy.dynamics!.wetPaint,!wasWet);
      expect(copy.dynamics!.randomStart,isTrue);
      expect(copy.linearEmission,isFalse);
      expect(copy.luminanceBlend,isTrue);
      expect(source.readAsBytesSync(),original);
    });
  }
  testWidgets('Source images replaces a matching grain only on Done', (t) async {
    final dir=Directory.systemTemp.createTempSync('source-studio');
    addTearDown(()=>dir.deleteSync(recursive:true));
    final prefs=BrushPreferences(File('${dir.path}/brushes.json'),LibraryBrush.parse(
        File('assets/brushes/android_presets.json').readAsStringSync()));
    final cv=(await t.runAsync(()=>convertProcreate('Vapor.brush',
        File('test/fixtures/procreate/Vapor.brush').readAsBytesSync())))!;
    final a=prefs.installPack(cv.pack).single;
    final b=prefs.installPack(cv.pack).single;
    final photo=File('${dir.path}/mask.png')..writeAsBytesSync(img.encodePng(
      img.Image(width:4,height:4)..setPixelRgb(1,1,255,255,255)));
    final previous=FilePickerPlatform.instance;
    FilePickerPlatform.instance=_Files()..nextFile=LinuxPlatformFile.fromPath(photo.path);
    addTearDown(()=>FilePickerPlatform.instance=previous);
    await t.pumpWidget(MaterialApp(theme:tipStrokeTheme(),
      home:Scaffold(body:libraryMenu(library:prefs,active:a))));
    for(final button in ['Cancel','Done']){
      await libraryAction(t,'Edit tip');
      await t.pumpAndSettle();
      await t.tap(find.text('Source images'));
      await t.pumpAndSettle();
      final picker=button=='Done'?find.text('Crop grain screenshot'):find.byTooltip('Import grain image');
      await t.ensureVisible(picker.first);
      await t.pumpAndSettle();
      await t.tap(picker.first);
      if(button=='Done'){
        for(final step in ['Preview','Invert preview','Use grain']){
          final action=find.text(step).last;
          for(int i=0;i<150 && find.text(step).evaluate().isEmpty;i++){
            await t.runAsync(()=>Future<void>.delayed(const Duration(milliseconds:12)));
            await t.pump(const Duration(milliseconds:20));
          }
          await t.pumpAndSettle();
          await t.ensureVisible(action);
          await t.tap(action);
          await t.pumpAndSettle();
        }
      }
      final share=find.textContaining('Also apply');
      for(int i=0;i<150 && share.evaluate().isEmpty;i++){
        await t.runAsync(()=>Future<void>.delayed(const Duration(milliseconds:12)));
        await t.pump(const Duration(milliseconds:20));
      }
      await t.ensureVisible(share);
      await t.pumpAndSettle();
      await t.tap(share);
      await t.pumpAndSettle();
      expect(sourceStatus(b,true),'Approximation');
      await t.tap(find.text(button));
      await t.pumpAndSettle();
      await settleWrites(t,prefs);
      expect(sourceStatus(b,true),button=='Done'?'Supplied or edited':'Approximation');
    }
    final restored=(await t.runAsync(()=>BrushPreferences.load(dir)))!;
    for(final tip in restored.brushes.where((tip)=>restored.custom.contains(tip.id))){
      expect(sourceStatus(tip,true),'Supplied or edited');
      expect(sourceStatus(tip,false),'Approximation');
      expect(tip.mask,a.mask);
      expect(tip.mask!.first,255);
      expect(tip.mask!,contains(lessThan(20)));
    }
  });
  testWidgets('landscape GIF export keeps Save reachable at large text sizes', (
    t,
  ) async {
    t.view.physicalSize = const Size(640, 280);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final doc = Sketch(width: 32, height: 32)..addFrame();
    await t.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: const TextScaler.linear(1.6)),
          child: child!,
        ),
        home: Builder(
          builder: (ctx) => Scaffold(
            body: TextButton(
              onPressed: () =>
                  showClipExport(ctx, timelineSource(doc), 'animation'),
              child: const Text('Export'),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('Export'));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    expect(find.text('Save').hitTestable(), findsOneWidget);
    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();
  });
  testWidgets('progress export previews duration when the speed changes', (
    t,
  ) async {
    final source = timelineSource(Sketch(width: 32, height: 32)..addFrame());
    await t.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showClipExport(
              context,
              source,
              'Drawing progress',
              progressAtSpeed: (_) => source,
            ),
            child: const Text('Export'),
          ),
        ),
      ),
    );
    await t.tap(find.text('Export'));
    await t.pumpAndSettle();
    expect(find.text('Duration · 0.17 s'), findsOneWidget);
    await t.tap(find.text('1× · 12 steps/s'));
    await t.pumpAndSettle();
    await t.tap(find.text('4× · 48 steps/s').last);
    await t.pumpAndSettle();
    expect(find.text('Duration · 0.04 s'), findsOneWidget);
    await t.tap(find.text('4× · 48 steps/s'));
    await t.pumpAndSettle();
    await t.tap(find.text('Custom duration…').last);
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextFormField).last, '0');
    await t.tap(find.text('Apply'));
    await t.pumpAndSettle();
    expect(find.text('Enter 1–3600 whole seconds'), findsOneWidget);
    await t.enterText(find.byType(TextFormField).last, '5');
    await t.tap(find.text('Apply'));
    await t.pumpAndSettle();
    expect(find.text('Custom · 5 s'), findsOneWidget);
  });
  testWidgets('motion export offers proportional sizes and the current frame', (
    t,
  ) async {
    var openedStill = false;
    final doc = Sketch(width: 101, height: 77)..addFrame();
    await t.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (ctx) => Scaffold(
            body: TextButton(
              onPressed: () => showClipExport(
                ctx,
                timelineSource(doc),
                'motion',
                exportCurrentFrame: () async {
                  openedStill = true;
                },
              ),
              child: const Text('Export'),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('Export'));
    await t.pumpAndSettle();
    await t.tap(find.text('Document size · 101 × 77'));
    await t.pumpAndSettle();
    await t.tap(find.text('25% · 25 × 19').last);
    await t.pumpAndSettle();
    expect(find.text('25% · 25 × 19').hitTestable(), findsOneWidget);
    await t.tap(find.text('Export current frame as an image'));
    await t.pumpAndSettle();
    expect(openedStill, isTrue);
    expect(find.text('Export motion'), findsNothing);
    expect(doc.selectedFrame, 1);
  });
  for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
    testWidgets('Files receives both numbered PNG sequences when drawing names match on $platform', (t) async {
      final root = Directory.systemTemp.createTempSync('batch-sequence');
      addTearDown(() => root.deleteSync(recursive: true));
      await t.pumpWidget(const MaterialApp(home: Scaffold()));
      final ctx = t.element(find.byType(Scaffold));
      final messenger = t.binding.defaultBinaryMessenger;
      const media = MethodChannel('dev.tipstroke/media');
      File? temporary;
      messenger.setMockMethodCallHandler(media, (call) async {
        expect(call.method, 'saveFileFromPath');
        expect(call.arguments['name'], 'Drawings.zip');
        final file = temporary = File(call.arguments['path']);
        final zip = ZipDecoder().decodeBytes(file.readAsBytesSync(), verify: true);
        expect(zip.files.map((e) => e.name), ['001-Scene.zip', '002-Scene.zip']);
        for (final entry in zip) {
          final frames = ZipDecoder().decodeBytes(entry.content, verify: true);
          expect(frames.files.map((f) => f.name), ['frame-000001.png', 'frame-000002.png', 'timing.json']);
        }
        return true;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(media, null));
      final saved = await t.runAsync(() async {
        final store = GalleryStore(root);
        await store.initialize();
        final doc = Sketch(width: 8, height: 8)..addFrame();
        final projects = [
          for (var i = 0; i < 2; i++)
            await store.create('Scene', initializeDrawing: (f) => SketchStore(f).save(doc)),
        ];
        return deliverSelectedMedia(ctx, projects, BatchFormat.sequence, 0, (_, _) {},
          destination: ExportDestination.files);
      });
      expect(saved, isTrue);
      expect(temporary!.existsSync(), isFalse);
    }, variant: TargetPlatformVariant.only(platform));
    testWidgets(
      'mobile movie export hands a completed file to Files and the media library on $platform',
      (t) async {
        final dir = Directory.systemTemp.createTempSync('movie-path');
        addTearDown(() => dir.deleteSync(recursive: true));
        final file = File('${dir.path}/film.mp4');
        const length = 600 * 1024 * 1024;
        final handle = file.openSync(mode: FileMode.write);
        handle.truncateSync(length);
        handle.closeSync();
        await t.pumpWidget(const MaterialApp(home: Scaffold()));
        final ctx = t.element(find.byType(Scaffold));
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        const media = MethodChannel('dev.tipstroke/media');
        final calls = <String>[];
        bool accept = false;
        messenger.setMockMethodCallHandler(media, (call) async {
          calls.add(call.method);
          expect(call.arguments, {
            'path': file.path,
            'name': 'film.mp4',
            'mime': 'video/mp4',
          });
          expect(file.lengthSync(), length);
          return call.method == 'saveFileFromPath' ? accept : null;
        });
        addTearDown(() => messenger.setMockMethodCallHandler(media, null));
        Future<bool> save(ExportDestination dest) =>
            deliverExportFile(ctx, dest, file, 'film.mp4', 'video/mp4');
        expect(await save(ExportDestination.files), isFalse);
        accept = true;
        expect(await save(ExportDestination.files), isTrue);
        expect(await save(ExportDestination.library), isTrue);
        expect(calls, [
          'saveFileFromPath',
          'saveFileFromPath',
          'saveToLibrary',
        ]);
      },
      variant: TargetPlatformVariant.only(platform),
    );
    testWidgets('GIF progress names the chosen library on $platform', (
      t,
    ) async {
      final releaseFrame = Completer<void>();
      final ClipSource source = (
        count: 2,
        fps: 8,
        width: 8,
        height: 8,
        frame: (int _) async {
          await releaseFrame.future;
          throw const FormatException('Unreadable frame');
        },
        ticks: (int _) => 1,
        renderVideo: null,
        playbackMode: PlaybackMode.loop,
        audio: const [],
        sameRenderedFrame: null,
      );
      final root = Directory.systemTemp.createTempSync('gif-progress');
      final original = PathProviderPlatform.instance;
      PathProviderPlatform.instance = _Paths(root);
      addTearDown(() {
        PathProviderPlatform.instance = original;
        root.deleteSync(recursive: true);
      });
      await t.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (ctx) => Scaffold(
              body: TextButton(
                onPressed: () => showClipExport(ctx, source, 'motion'),
                child: const Text('Export'),
              ),
            ),
          ),
        ),
      );
      Future<void> waitFor(String label) async {
        for (var i = 0; i < 50 && find.text(label).evaluate().isEmpty; i++) {
          await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await t.pump(const Duration(milliseconds: 350));
        }
        expect(find.text(label), findsOneWidget);
      }

      await t.tap(find.text('Export'));
      await t.pumpAndSettle();
      await t.tap(find.text('Save'));
      final library = platform == TargetPlatform.iOS ? 'Photos' : 'Gallery';
      await waitFor(library);
      await t.pumpAndSettle();
      await t.tap(find.text(library));
      await waitFor('$library · 0 of 2 frames');
      releaseFrame.complete();
      await waitFor('Export failed. FormatException: Unreadable frame');
      expect(find.text('$library · 0 of 2 frames'), findsNothing);
    }, variant: TargetPlatformVariant.only(platform));
    testWidgets(
      'media export defaults, preferences and original bytes on $platform',
      (t) async {
        final dir = Directory.systemTemp.createTempSync('export-pref-');
        final original = PathProviderPlatform.instance;
        PathProviderPlatform.instance = _Paths(dir);
        addTearDown(() {
          PathProviderPlatform.instance = original;
          dir.deleteSync(recursive: true);
        });
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        const channel = MethodChannel('dev.tipstroke/media');
        final bytes = Uint8List.fromList([71, 73, 70, 56, 57, 97, 0, 255, 0]);
        String? path;
        messenger.setMockMethodCallHandler(channel, (call) async {
          expect(call.method, 'saveToLibrary');
          expect(call.arguments['mime'], 'image/gif');
          expect(call.arguments['name'], 'motion.gif');
          path = call.arguments['path'];
          expect(File(path!).readAsBytesSync(), bytes);
          return null;
        });
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
        late BuildContext ctx;
        await t.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (c) {
                  ctx = c;
                  return const SizedBox();
                },
              ),
            ),
          ),
        );
        final library = platform == TargetPlatform.iOS ? 'Photos' : 'Gallery';
        Future<void> cycle() async {
          await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 15)),
          );
          await t.pump(const Duration(milliseconds: 350));
        }

        Future<T> finish<T>(Future<T> future) async {
          var complete = false;
          future.whenComplete(() => complete = true);
          for (var i = 0; !complete && i < 80; i++) {
            await cycle();
          }
          expect(complete, true);
          return future;
        }

        Future<void> waitFor(String label) async {
          for (var i = 0; i < 50 && find.text(label).evaluate().isEmpty; i++) {
            await cycle();
          }
          expect(find.text(label), findsOneWidget);
          await t.pumpAndSettle();
        }

        final first = chooseExportDestination(ctx, 'image/gif');
        await waitFor(library);
        await t.tap(find.text('Cancel'));
        await t.pumpAndSettle();
        expect(await first, isNull);
        final settingFile = File('${dir.path}/tipstroke-export-destination');
        settingFile.writeAsBytesSync([0xff, 0xfd]);
        final corrupt = chooseExportDestination(ctx, 'image/gif');
        await waitFor(library);
        await t.tap(find.text(library));
        await t.pumpAndSettle();
        expect(await finish(corrupt), ExportDestination.library);
        for (final preferred in [
          ExportDestination.library,
          ExportDestination.files,
          ExportDestination.ask,
        ]) {
          final setting = showExportSettings(ctx);
          await waitFor('Ask every time');
          final label = preferred == ExportDestination.library
              ? library
              : preferred == ExportDestination.files
              ? 'Files'
              : 'Ask every time';
          await t.tap(find.text(label));
          await t.pumpAndSettle();
          await finish(setting);
          final chosen = chooseExportDestination(ctx, 'image/gif');
          if (preferred == ExportDestination.ask) {
            await waitFor(library);
            await t.tap(find.text(library));
            await t.pumpAndSettle();
          }
          expect(
            await finish(chosen),
            preferred == ExportDestination.ask
                ? ExportDestination.library
                : preferred,
          );
        }
        expect(
          await chooseExportDestination(ctx, 'application/zip'),
          ExportDestination.files,
        );
        expect(
          await t.runAsync(
            () => deliverExport(
              ctx,
              ExportDestination.library,
              'motion.gif',
              bytes,
              'image/gif',
            ),
          ),
          true,
        );
        expect(File(path!).existsSync(), false);
        final previousFiles = FilePickerPlatform.instance;
        final files = _Files();
        FilePickerPlatform.instance = files;
        addTearDown(() => FilePickerPlatform.instance = previousFiles);
        await finish(choosePhoto());
        expect(files.picked, FileType.image);
        final importSetting = showImageImportSettings(ctx);
        await waitFor('Image import picker');
        await t.tap(find.text('Files'));
        await t.pumpAndSettle();
        await finish(importSetting);
        await finish(choosePhoto());
        expect(files.picked, FileType.custom);
        expect(files.extensions, containsAll(['png', 'gif']));
        expect(settingFile.readAsStringSync(), 'ask');
        messenger.setMockMethodCallHandler(channel, (_) async {
          throw PlatformException(code: 'permission', message: 'Access denied');
        });
        final retry = deliverExport(
          ctx,
          ExportDestination.library,
          'motion.gif',
          bytes,
          'image/gif',
        );
        await waitFor('Save to Files');
        expect(files.saved, isNull);
        await t.tap(find.text('Save to Files'));
        await t.pumpAndSettle();
        expect(await finish(retry), true);
        expect(files.saved, same(bytes));
        final projects = (await t.runAsync(() async {
          final gallery = GalleryStore(dir);
          await gallery.initialize();
          final result = <GalleryProject>[];
          for (final paper in [0xff112233, 0xff446688]) {
            final doc = Sketch(width: 8, height: 8)
              ..setBackground(paper, 1)
              ..addFrame();
            result.add(
              await gallery.create(
                'Same name',
                initializeDrawing: (f) => SketchStore(f).save(doc),
              ),
            );
          }
          return result;
        }))!;
        const sharing = MethodChannel('dev.fluttercommunity.plus/share');
        final shared = <File>[];
        var dismissShare = false;
        messenger.setMockMethodCallHandler(sharing, (call) async {
          expect(call.method, 'share');
          expect(call.arguments['originWidth'], greaterThan(0));
          expect(call.arguments['originHeight'], greaterThan(0));
          for (final path in call.arguments['paths'] as List) {
            final attachment = File(path as String);
            expect(attachment.existsSync(), isTrue);
            shared.add(attachment);
          }
          expect(call.arguments['mimeTypes'], everyElement('image/gif'));
          if (shared.length == 1)
            expect(shared.single.readAsBytesSync(), bytes);
          return dismissShare ? '' : 'test';
        });
        addTearDown(() => messenger.setMockMethodCallHandler(sharing, null));
        expect(
          await t.runAsync(
            () => deliverExport(
              ctx,
              ExportDestination.share,
              'motion.gif',
              bytes,
              'image/gif',
            ),
          ),
          isTrue,
        );
        expect(shared.single.existsSync(), isFalse);
        shared.clear();
        dismissShare = true;
        expect(
          await t.runAsync(
            () => deliverSelectedMedia(
              ctx,
              projects,
              BatchFormat.gif,
              0,
              (_, _) {},
              share: true,
            ),
          ),
          isFalse,
        );
        expect(shared.map((f) => f.path).toSet(), hasLength(2));
        expect(shared.every((f) => !f.existsSync()), isTrue);
        final staged = <String, Uint8List>{};
        messenger.setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'saveFileFromPath') {
            files.saved = File(
              call.arguments['path'] as String,
            ).readAsBytesSync();
            return true;
          }
          expect(call.method, 'saveBatchToLibrary');
          for (final file in call.arguments['files'] as List) {
            expect(file['name'], 'Same name.gif');
            expect(file['mime'], 'image/gif');
            final f = File(file['path'] as String);
            staged[f.path] = f.readAsBytesSync();
          }
          throw PlatformException(code: 'permission');
        });
        late Future<bool> batch;
        await t.runAsync(() async {
          batch = deliverSelectedMedia(
            ctx,
            projects,
            BatchFormat.gif,
            0,
            (_, __) {},
          );
          await Future<void>.delayed(const Duration(milliseconds: 10));
        });
        await waitFor('Save to Files');
        await t.tap(find.text('Save to Files'));
        await t.pumpAndSettle();
        expect(await finish(batch), true);
        expect(staged.length, 2);
        final zip = ZipDecoder().decodeBytes(files.saved!);
        for (final item in staged.entries) {
          expect(File(item.key).existsSync(), false);
          expect(zip.findFile(item.key.split('/').last)!.content, item.value);
        }
        await t.pumpAndSettle();
      },
      variant: TargetPlatformVariant.only(platform),
    );
  }
}
