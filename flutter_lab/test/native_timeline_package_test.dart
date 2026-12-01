import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:ink_lab/native_import.dart';
import 'package:ink_lab/native_package.dart';
import 'package:ink_lab/native_package_picker.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/video_edit.dart';
import 'dart:ui';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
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
          [VideoClip('clip', asset.id, 'Page', 0, 1000000)],
        ),
      );
      art.pendingVideoSources[asset.fileName] = file;
      art.seekVideo(123456);
      final archive = File('${temp.path}/both.tipstroke');
      await archive.writeAsBytes(
        encodeNativePackages([
          (drawing: art.snapshotForDisk(), name: 'Media'),
          (drawing: Sketch().snapshotForDisk(), name: 'Other'),
        ]),
      );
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
