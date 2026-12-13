import 'dart:convert';
import 'dart:io';
import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:ink_lab/media_import.dart';
import 'package:ink_lab/cel_tiles.dart';
import 'package:image/image.dart' as img;
import 'package:ink_lab/native_import.dart';
import 'package:ink_lab/photo_layer.dart';
import 'package:ink_lab/warp_mesh.dart';
import 'package:ink_lab/native_package.dart';
import 'package:ink_lab/progress_recording.dart';
import 'package:ink_lab/native_package_picker.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/sketch_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('linked paint recolors all cels, preserves coverage and exports colored native pixels', () async {
    const red = 0xffc04020, blue = 0xff1040a0;
    final doc = Sketch(width: 32, height: 24)
      ..tool = DrawingTool.pen
      ..nib = InkNib.direct
      ..size = 5
      ..color = red;
    void dot(int x) {
      doc.start(Offset(x.toDouble(), 12), 1, 0, 0);
      doc.finish();
    }
    dot(4);
    doc.addLinkedColorLayer(red, name: 'Jacket lining');
    doc.tipOpacity = .5;
    dot(12);
    final alpha = doc.read(12, 12) >>> 24;
    expect(alpha, inInclusiveRange(1, 254));
    doc.addFrame(duplicate: true);
    dot(22);
    final history = doc.undoCount;
    expect(doc.changeLinkedColor(1, blue), isTrue);
    expect(doc.undoCount, history + 1);
    final ink = (alpha << 24) | (blue & 0xffffff);
    void check(Sketch copy) {
      for (final frame in [0, 1]) {
        copy.selectFrame(frame);
        expect(copy.layerName(1), 'Jacket lining');
        expect(copy.layerLinkedColor(1), blue);
        expect(copy.layerPixel(0, 4, 12), red);
        expect(copy.compositePixel(12, 12, includeBackground: false), ink);
        expect(copy.compositeTile(0)![12 * Sketch.tileSize + 12], ink);
        expect(copy.layerPixel(1, 22, 12), frame == 0 ? 0 : ink);
      }
    }
    check(doc);
    doc.undo();
    expect(doc.layerLinkedColor(1), red);
    doc.redo();
    final dir = await Directory.systemTemp.createTemp('linked-paint');
    addTearDown(() => dir.delete(recursive: true));
    final store = SketchStore(File('${dir.path}/test.sketch'));
    await store.save(doc);
    final reopened = Sketch();
    await store.open(reopened);
    check(reopened);
    final package = File('${dir.path}/linked.tipstroke');
    writeNativePackages(package, [(name: 'Linked', drawing: doc.snapshotForDisk())]);
    final archive = ZipDecoder().decodeBytes(await package.readAsBytes());
    final nativeTile = archive.files.firstWhere((file) =>
        file.name.endsWith('/layers/${doc.layerId(1)}/tiles/0_0.png'));
    final pixel = img.decodePng(nativeTile.content)!.getPixel(12, 12);
    expect([pixel.r, pixel.g, pixel.b, pixel.a], [16, 64, 160, alpha]);
    check((await openNativePackage(package)).single.sketch);
  });

  test('importing a painted native animation keeps inactive raster cels compressed', () async {
    final directory = await Directory.systemTemp.createTemp('native-painted-cels');
    addTearDown(() => directory.delete(recursive: true));
    const count = 68;
    final png = img.encodePng(img.Image(width: 256, height: 256, numChannels: 4)
      ..clear(img.ColorRgba8(21, 37, 65, 255)));
    await File('${directory.path}/manifest.json').writeAsString(jsonEncode({
      'schemaVersion': 14, 'widthPx': 256, 'heightPx': 256, 'name': 'Sequence',
      'layers': [{'id': 'ink', 'name': 'Ink', 'kind': 'raster'}],
      'animation': {
        'frames': [for (var i = 0; i < count; i++) {'id': 'f$i'}],
        'selectedIndex': 0,
      },
    }));
    for (var i = 0; i < count; i++) {
      final folder = await Directory('${directory.path}/animation/cels/ink/f$i').create(recursive: true);
      await File('${folder.path}/0_0.png').writeAsBytes(png);
    }
    final doc = (await importNativeDrawing(directory)).sketch;
    expect(doc.selectedFrame, 0);
    expect(doc.read(200, 200), 0xff152541);
    final last = doc.snapshotForDisk().layers.single.cels['f67'];
    expect(last, isA<CelTiles>());
    expect((last as CelTiles).residentBuffers, isEmpty);
    final store = SketchStore(File('${directory.path}/copy.sketch'));
    await store.save(doc);
    final reopened = Sketch();
    await store.open(reopened);
    await reopened.prepareFrame(67, () => true);
    reopened.selectFrame(67);
    expect(reopened.read(200, 200), 0xff152541);
  });

  test('moving native photos compact late poses and reuse a held pose', () async {
    final dir = await Directory.systemTemp.createTemp('native-moving-photo');
    addTearDown(() => dir.delete(recursive: true));
    final assets = await Directory('${dir.path}/assets').create();
    final png = img.encodePng(img.Image(width: 16, height: 16, numChannels: 4)
      ..clear(img.ColorRgba8(90, 25, 210, 255)));
    await File('${assets.path}/photo.source').writeAsBytes(png);
    Map<String, dynamic> pose(int i) => {
      'centerX': 230 + i.clamp(0, 20), 'centerY': 240, 'scale': 28,
    };
    await File('${dir.path}/manifest.json').writeAsString(jsonEncode({
      'schemaVersion': 14, 'widthPx': 512, 'heightPx': 512, 'name': 'Moving actor',
      'layers': [{'id': 'photo', 'kind': 'image', 'name': 'Actor',
        'originalWidthPx': 16, 'originalHeightPx': 16, ...pose(0)}],
      'animation': {
        'frames': [for (var i = 0; i <= 21; i++) {'id': 'f$i'}],
        'selectedIndex': 0,
        'imageCels': [{'layerId': 'photo', 'frames': [
          for (var i = 0; i <= 21; i++) {'frameId': 'f$i', ...pose(i)},
        ]}],
      },
    }));
    final sketch = (await importNativeDrawing(dir)).sketch;
    final cels = sketch.snapshotForDisk().layers.single.cels;
    expect(cels['f20'], isA<CelTiles>());
    final moving = cels['f20'] as CelTiles, held = cels['f21'] as CelTiles;
    expect(moving.encoded, isNotEmpty);
    expect(held.encoded.values.first, same(moving.encoded.values.first));
    expect(held.residentBuffers, isEmpty);
    await sketch.prepareFrame(21, () => true);
    sketch.selectFrame(21);
    final pose21 = sketch.layerPhoto(0)!;
    expect(pose21.x, 250);
    expect(sketch.read(150, 150), 0xff5a19d2);
    await sketch.placePhoto(0, pose21.positioned(1000, 240, 28, 0));
    expect(sketch.read(150, 150), 0);
    sketch.selectFrame(20);
    expect(sketch.read(150, 150), 0xff5a19d2);
  });

  test('a flat photo cel survives exchange with a cropped warped cel selected', () async {
    final directory = await Directory.systemTemp.createTemp('native-flat-photo');
    addTearDown(() => directory.delete(recursive: true));
    final png = img.encodePng(img.Image(width: 8, height: 8, numChannels: 4)
      ..clear(img.ColorRgba8(255, 0, 0, 255)));
    final flat = PhotoLayer.fromMetadata({
      'width': 8, 'height': 8, 'imageBytes': png.length, 'masks': [],
      'x': 12, 'y': 12, 'scale': 1, 'angle': 0, 'filtered': false,
      'stretchX': 1, 'stretchY': 1,
    }, png);
    final sketch = Sketch(width: 32, height: 32);
    await sketch.placePhoto(0, flat);
    sketch.addFrame();
    await sketch.placePhoto(0, flat);
    sketch.addFrame();
    final shaped = flat.withMesh(WarpMesh.identity())
        .croppedToCanvasRect(const Rect.fromLTWH(12, 8, 4, 8));
    await sketch.placePhoto(0, shaped);
    final file = File('${directory.path}/photo.tipstroke');
    writeNativePackages(file, [(name: 'Photo animation', drawing: sketch.snapshotForDisk())]);
    await visitNativePackage(file, (_, _, copy, _) async {
      expect(copy.selectedFrame, 2);
      expect(copy.layerPhoto(0)!.crop, shaped.crop);
      expect(copy.layerPhoto(0)!.warp, shaped.warp);
      expect(copy.read(9, 10), 0);
      copy.selectFrame(0);
      expect(copy.layerPhoto(0)!.crop, isNull);
      expect(copy.layerPhoto(0)!.warp, isNull);
      expect(copy.read(9, 10), 0xffff0000);
      final pixels = copy.tiles.single;
      copy.selectFrame(1);
      expect(copy.tiles.single, same(pixels));
      await copy.placePhoto(0, flat.positioned(24, 24, 1, 0));
      expect(copy.read(9, 10), 0);
      copy.selectFrame(0);
      expect(copy.read(9, 10), 0xffff0000);
    });
  });
  test('editable transfer replays Flutter pixels and continues recording', () async {
    final temp = await Directory.systemTemp.createTemp('editable-progress');
    addTearDown(() => temp.delete(recursive: true));
    final sketch = Sketch(width: 32, height: 32);
    final recording = ProgressRecording(Directory('${temp.path}/original/sketch.bin.progress'));
    await recording.open(sketch);
    sketch
      ..tool = DrawingTool.pen
      ..color = 0xffab1234
      ..size = 3
      ..start(const Offset(8, 8), 1, 0, 0)
      ..finish();
    recording.capture(sketch);
    await recording.drained;
    sketch.progressDirectory = recording.directory;
    final file = File('${temp.path}/transfer.tipstroke');
    writeNativePackages(file, [(name: 'With replay', drawing: sketch.snapshotForDisk())]);
    final saved = SketchStore(File('${temp.path}/copy/sketch.bin'));
    await visitNativePackage(file, (_, _, copy, _) async {
      await persistImportedMedia(copy, saved.file.parent);
      await saved.save(copy);
    });
    await recording.directory.delete(recursive: true);
    final reopened = Sketch();
    await saved.open(reopened);
    final retained = ProgressRecording(reopened.progressDirectory!);
    await retained.open(reopened);
    expect(retained.count, 2);
    expect((await retained.frame(0)).read(8, 8), 0);
    expect((await retained.frame(1)).read(8, 8), 0xffab1234);
    retained.capture(reopened);
    await retained.drained;
    expect(retained.count, 3);
    expect(retained.stopped, isNull);
  });
  test('missing replay pixels leave no partial imported recording', () async {
    final temp = await Directory.systemTemp.createTemp('missing-progress');
    addTearDown(() => temp.delete(recursive: true));
    final replay = Directory('${temp.path}/import/flutter-progress-v1');
    await replay.create(recursive: true);
    final manifest = {
      'format': 'tipstroke.tiles',
      'version': 1,
      'revision': 'ab',
      'width': 32,
      'height': 32,
      'layers': [
        {'tiles': <String, String>{}},
      ],
    };
    await File('${replay.path}/frame-000000.json').writeAsString(jsonEncode(manifest));
    manifest['layers'] = [
      {'tiles': {'0': '0123456789abcdef01234567-0.z'}},
    ];
    await File('${replay.path}/frame-000001.json').writeAsString(jsonEncode(manifest));
    final project = Directory('${temp.path}/project');
    final sketch = Sketch()..progressDirectory = replay;
    await expectLater(persistImportedMedia(sketch, project), throwsFormatException);
    expect(await project.list().toList(), isEmpty);
  });
  test(
    'editable copies keep native Android and Apple replay files across reopen and re-export',
    () async {
      final temp = await Directory.systemTemp.createTemp(
        'native-replay-transfer',
      );
      addTearDown(() => temp.delete(recursive: true));
      final blank = encodeNativePackage((
        name: 'With progress',
        drawing: Sketch().snapshotForDisk(),
      ));
      final archive = ZipDecoder().decodeBytes(blank);
      final manifest = archive.files.singleWhere(
        (f) => f.name.endsWith('/manifest.json'),
      );
      final prefix = manifest.name.substring(0, manifest.name.lastIndexOf('/'));
      final tsr = await File(
        '../drawing-android/src/test/resources/recording/v1.tsr',
      ).readAsBytes();
      final history = {
        'process.tsr': tsr,
        'process-portable.tsr': tsr,
        'ios-progress/index.json': utf8.encode('{"version":1,"count":1}'),
        'ios-progress/00000.action': [1, 5, 9],
        'ios-progress/android-prefix.json': utf8.encode('{"count":1}'),
      };
      for (final entry in history.entries) {
        archive.add(ArchiveFile.bytes('$prefix/${entry.key}', entry.value));
      }
      final input = await File(
        '${temp.path}/import.tipstroke',
      ).writeAsBytes(ZipEncoder().encodeBytes(archive));
      final saved = SketchStore(File('${temp.path}/copy/sketch.bin'));
      await visitNativePackage(input, (_, _, sketch, _) async {
        await persistImportedMedia(sketch, saved.file.parent);
        await saved.save(sketch);
      });
      await input.delete();
      final reopened = Sketch();
      await saved.open(reopened);
      final exported = ZipDecoder().decodeBytes(
        encodeNativePackage((
          name: 'Edited',
          drawing: reopened.snapshotForDisk(),
        )),
        verify: true,
      );
      for (final entry in history.entries) {
        expect(
          exported.files
              .singleWhere((f) => f.name.endsWith('/${entry.key}'))
              .content,
          entry.value,
        );
      }
    },
  );
  test(
    'ambiguous duplicate project files are rejected before import',
    () async {
      final dir = await Directory.systemTemp.createTemp('duplicate-project');
      addTearDown(() => dir.delete(recursive: true));
      final stream = OutputMemoryStream();
      final encoder = ZipEncoder()..startEncode(stream);
      encoder.add(ArchiveFile.string('gallery.json', '{}'));
      encoder.add(ArchiveFile.string('gallery.json', '{"items":[]}'));
      encoder.endEncode();
      final file = await File(
        '${dir.path}/duplicate.tipstroke',
      ).writeAsBytes(stream.getBytes());
      await expectLater(
        openNativePackage(file),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'reason',
            'Duplicate project file.',
          ),
        ),
      );
    },
  );
  test('a damaged stored file fails before any drawing is imported', () async {
    final dir = await Directory.systemTemp.createTemp('damaged-project');
    addTearDown(() => dir.delete(recursive: true));
    final blank = encodeNativePackage((
      name: 'Blank',
      drawing: Sketch().snapshotForDisk(),
    ));
    final archive = ZipDecoder().decodeBytes(blank);
    const original = 'Original media payload';
    archive.add(
      ArchiveFile.string('media/check.txt', original)
        ..compression = CompressionType.none,
    );
    final bytes = ZipEncoder().encodeBytes(archive);
    final offset = latin1.decode(bytes).indexOf(original);
    expect(offset, greaterThan(0));
    bytes[offset] ^= 1;
    final file = await File(
      '${dir.path}/damaged.tipstroke',
    ).writeAsBytes(bytes);
    var imported = false;
    await expectLater(
      visitNativePackage(file, (_, _, _, _) async {
        imported = true;
      }),
      throwsA(
        isA<FormatException>().having(
          (e) => e.message,
          'damaged file',
          contains('media/check.txt'),
        ),
      ),
    );
    expect(imported, isFalse);
  });
  test('GIF imports report the average rate of their actual frame delays', () async {
    final dir = await Directory.systemTemp.createTemp('gif-rate');
    addTearDown(() => dir.delete(recursive: true));
    final image = img.Image(width: 4, height: 4);
    final gif = img.GifEncoder()
      ..addFrame(image, duration: 4)
      ..addFrame(image, duration: 6);
    final file = await File('${dir.path}/timed.gif').writeAsBytes(gif.finish()!);
    final imported = await ImportedClip.read(file, 'timed.gif');
    expect(imported.asset.durationUs, 100000);
    expect(imported.asset.frameRate, 20);
    expect(VideoAsset.fromJson(imported.asset.json).frameRate, 20);
  });

  test(
    'long source videos use the device metadata reader and enforce the portable limit only on packaging',
    () async {
      final dir = await Directory.systemTemp.createTemp('disk-video-import');
      addTearDown(() => dir.delete(recursive: true));
      final movie = File('${dir.path}/episode.mp4');
      final handle = await movie.open(mode: FileMode.write);
      await handle.truncate(nativePackageByteLimit + 1);
      await handle.close();
      const channel = MethodChannel('dev.tipstroke/media');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'videoInfo');
        expect(call.arguments['path'], movie.path);
        return {
          'width': 1920,
          'height': 1080,
          'durationMs': 1200000,
          'frameRate': 24.0,
        };
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final source = await ImportedClip.read(movie, 'episode.mp4');
      expect(source.asset.frameRate, 24);
      final doc = Sketch()..setVideoEdit(source.appendTo(null));
      doc.pendingVideoSources[source.asset.fileName] = movie;
      expect(doc.videoEdit!.durationUs, 1200000000);
      expect(
        () => writeNativePackages(File('${dir.path}/episode.tipstroke'), [
          (name: 'Episode', drawing: doc.snapshotForDisk()),
        ]),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'limit',
            contains('2 GiB'),
          ),
        ),
      );
      final actorFile = File('${dir.path}/actor.png');
      await actorFile.writeAsBytes(
        img.encodePng(img.Image(width: 8, height: 8)),
      );
      final actor = await ImportedClip.read(actorFile, 'Actor.png');
      doc.pendingVideoSources[actor.asset.fileName] = actorFile;
      final split = actor
          .appendTo(doc.videoEdit, overlayAt: 0)
          .split(0, 1000000, 'later');
      doc.setVideoEdit(split.remove(0));
      expect(doc.videoEdit!.assets, contains(source.asset.id));
      doc.setVideoEdit(doc.videoEdit!.remove(0));
      final drawing = doc.snapshotForDisk();
      expect(drawing.videoSources.keys, [actor.asset.fileName]);
      final package = File('${dir.path}/actor.tipstroke');
      writeNativePackages(package, [(name: 'Actor', drawing: drawing)]);
      expect(await package.length(), lessThan(1024 * 1024));
      doc.undo();
      expect(
        doc.snapshotForDisk().videoSources[source.asset.fileName]?.path,
        movie.path,
      );
      expect(await movie.length(), nativePackageByteLimit + 1);
    },
  );
  test(
    'a native selected cel loads from its frame directory, with legacy base fallback',
    () async {
      final temp = await Directory.systemTemp.createTemp('native-selected-cel');
      addTearDown(() => temp.delete(recursive: true));
      await File('${temp.path}/manifest.json').writeAsString(
        jsonEncode({
          'schemaVersion': 14,
          'name': 'Cel locations',
          'widthPx': 12,
          'heightPx': 12,
          'layers': [
            {'id': 'ink', 'kind': 'raster', 'name': 'Ink'},
          ],
          'animation': {
            'frames': [
              {'id': 'a'},
              {'id': 'b'},
            ],
            'selectedIndex': 1,
          },
        }),
      );
      final tiles = img.Image(width: 256, height: 256, numChannels: 4);
      Future<File> tile(String path, int x) async {
        tiles.clear();
        tiles.setPixelRgba(x, 6, 48, 96, 160, 255);
        final file = File('${temp.path}/$path/0_0.png');
        await file.parent.create(recursive: true);
        return file.writeAsBytes(img.encodePng(tiles));
      }

      await tile('layers/ink/tiles', 8);
      await tile('animation/cels/ink/a', 2);
      final current = await tile('animation/cels/ink/b', 4);
      final doc = (await importNativeDrawing(temp)).sketch;
      expect(doc.read(4, 6), 0xff3060a0);
      expect(doc.read(8, 6), 0);
      doc.selectFrame(0);
      expect(doc.read(2, 6), 0xff3060a0);
      await current.delete();
      final legacy = (await importNativeDrawing(temp)).sketch;
      expect(legacy.read(8, 6), 0xff3060a0);
      expect(legacy.read(4, 6), 0);
    },
  );
  test('older timelines keep the native onion defaults in editable exchange', () async {
    final temp = await Directory.systemTemp.createTemp('older-onion-settings');
    addTearDown(() => temp.delete(recursive: true));
    final sketch = Sketch(width: 8, height: 8)..addFrame();
    final drawing = sketch.snapshotForDisk();
    for (final key in ['onionBefore', 'onionAfter', 'onionOpacity']) {
      drawing.timeline!.remove(key);
    }
    final file = File('${temp.path}/drawing.tipstroke');
    await file.writeAsBytes(encodeNativePackage((drawing: drawing, name: 'Walk')));
    final read = (await openNativePackage(file)).single.sketch;
    expect(read.frameCount, 2);
    expect([read.onionBefore, read.onionAfter, read.onionOpacity], [1, 1, .3]);
  });

  test('editable exchange preserves an owned single-frame timeline', () async {
    final temp = await Directory.systemTemp.createTemp('single-frame-package');
    addTearDown(() => temp.delete(recursive: true));
    final art = Sketch(width: 8, height: 8)
      ..setExposure(4)
      ..setFps(24)
      ..setPlaybackMode(PlaybackMode.once)
      ..setOnionSettings(2, 0, .6)
      ..setTimelineBackground(0, true)
      ..setFrameMediaTiming(0, sourceTimeUs: 20000, durationUs: 100000);
    final file = File('${temp.path}/drawing.tipstroke');
    await file.writeAsBytes(
      encodeNativePackage((drawing: art.snapshotForDisk(), name: 'Title card')),
    );
    final read = (await openNativePackage(file)).single.sketch;
    expect(read.frameCount, 1);
    expect(read.frameExposure(0), 4);
    expect(read.frameSourceTimeUs(0), 20000);
    expect(read.frameDurationUs(0), 100000);
    expect(read.fps, 24);
    expect(read.playbackMode, PlaybackMode.once);
    expect([read.onionBefore, read.onionAfter, read.onionOpacity], [2, 0, .6]);
    expect(read.isTimelineBackground(0), true);
  });
  test(
    'editable batch retains frame exposures, shared background, original media and timing',
    () async {
      final temp = await Directory.systemTemp.createTemp('timeline-package');
      addTearDown(() => temp.delete(recursive: true));
      final art = Sketch(width: 64, height: 64)
        ..setTimelineBackground(0, true)
        ..addLayer();
      art.tool = DrawingTool.pen;
      art.start(const Offset(12, 12), 1, 0, 0);
      art.finish();
      art.addFrame();
      art.start(const Offset(35, 35), 1, 0, 0);
      art.finish();
      art.setExposure(3);
      art.setFrameMediaTiming(1, sourceTimeUs: 100001, durationUs: 40000);
      final asset = VideoAsset(
        'still',
        'Page',
        'image',
        'still.png',
        1000000,
        nativeMetadata: {
          'width': 3,
          'height': 2,
          'frameRate': 24.0,
          'canvasScale': 1,
        },
      );
      final file = File('${temp.path}/still.png');
      await file.writeAsBytes(img.encodePng(img.Image(width: 3, height: 2)));
      art.setVideoEdit(
        VideoEdit(
          {asset.id: asset},
          [
            VideoClip('clip', asset.id, 'Page', 0, 1000000),
            VideoClip(
              'actor',
              asset.id,
              'Actor',
              0,
              500000,
              keys: [const ClipKey(0, ClipPose(x: .2))],
              abovePaintLayer: art.layerId(0),
            ),
          ],
          gapsUs: {'clip': 100000},
          drawingEndUs: 1500000,
          overlayStarts: {'actor': 200000},
        ),
      );
      art.pendingVideoSources[asset.fileName] = file;
      art.seekVideo(123456);
      final archive = File('${temp.path}/both.tipstroke');
      writeNativePackages(archive, [
        (drawing: art.snapshotForDisk(), name: 'Media'),
        (drawing: Sketch().snapshotForDisk(), name: 'Other'),
      ]);
      final out = Directory('${temp.path}/saved')..createSync();
      await openNativePackage(
        archive,
        persist: (items) async {
          expect(items.map((d) => d.name), ['Media', 'Other']);
          final doc = items.first.sketch;
          await persistImportedMedia(doc, out);
          expect(doc.isTimelineBackground(0), true);
          expect(doc.selectedFrame, 1);
          expect(doc.frameExposure(1), 3);
          expect(doc.frameSourceTimeUs(1), 100001);
          expect(doc.frameDurationUs(1), 40000);
          expect(doc.read(35, 35), art.read(35, 35));
          expect(doc.read(12, 12), 0);
          doc.selectFrame(0);
          expect(doc.read(12, 12), isNot(0));
          expect(doc.videoEdit!.assets['still']!.nativeMetadata!['width'], 3);
          expect(doc.videoEdit!.startUs(0),100000);
          expect(doc.videoEdit!.durationUs,1500000);
          expect(doc.videoEdit!.samples(0),isEmpty);
          expect(doc.videoEdit!.samples(1400000),isEmpty);
          expect(doc.videoEdit!.overlayStarts, {'actor': 200000});
          expect(doc.videoEdit!.clips.last.abovePaintLayer, doc.layerId(0));
          expect(doc.videoEdit!.samples(220000).last.clip.poseAt(20000).x, .2);
          expect(doc.videoPositionUs, 123456);
        },
      );
      expect(
        await File('${out.path}/media/still.img').readAsBytes(),
        await file.readAsBytes(),
      );
    },
  );
}
