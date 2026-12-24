import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'media_preferences.dart';

import 'photo_layer.dart';
import 'quick_crop.dart';
import 'resolution_dialog.dart';
import 'sketch.dart';

typedef _Target = (int, String, String);

_Target _target(Sketch doc) => (
  doc.generation,
  doc.layerId(doc.activeLayer),
  doc.frameId(doc.selectedFrame),
);

void _checkTarget(Sketch doc) {
  if (doc.layerCount >= Sketch.maxLayers) {
    throw const FormatException('The drawing has reached its 64-layer limit.');
  }
  if (!doc.mediaDrawingActive) {
    throw const FormatException('Choose a drawing frame to import a photo.');
  }
}

Future<bool> importLayerPhoto(BuildContext context, Sketch doc) async {
  _checkTarget(doc);
  final target = _target(doc);
  final file = await choosePhoto();
  if (file == null || !context.mounted) return false;
  final selection = await _selectPhoto(context, file, 'Import');
  if (selection == null || !context.mounted) return false;
  final (photo, area) = selection;
  final bytes = await photo.cropped(area);
  if (!context.mounted) return false;
  return _place(doc, bytes, file.name, target);
}

Future<(ImportPhoto, Crop)?> _selectPhoto(
  BuildContext context,
  PlatformFile file,
  String action,
) async {
  final photo = await ImportPhoto.open(await readPhoto(file));
  if (photo.bounds.width * photo.bounds.height > 64 * 1024 * 1024) {
    throw const FormatException('Image too large. Choose a smaller image.');
  }
  if (!context.mounted) return null;
  final area = await photo.select(context, action);
  return area == null ? null : (photo, area);
}

enum ImageImportPicker { library, files }

String _sourceLabel(ImageImportPicker value) => value == ImageImportPicker.files
    ? 'Files'
    : defaultTargetPlatform == TargetPlatform.iOS
    ? 'Photos'
    : 'Gallery';

Future<void> showImageImportSettings(BuildContext context) =>
    MediaPreference.importPicker.choose(
      context,
      title: 'Image import picker',
      values: ImageImportPicker.values,
      label: _sourceLabel,
    );

Future<PlatformFile?> choosePhoto({String title = 'Import photo'}) async {
  final files =
      await MediaPreference.importPicker.read() == ImageImportPicker.files.name;
  return FilePicker.pickFile(
    dialogTitle: title,
    type: files ? FileType.custom : FileType.image,
    allowedExtensions: files
        ? [
            'png',
            'jpg',
            'jpeg',
            'gif',
            'webp',
            'bmp',
            'heic',
            'heif',
            'avif',
            'tif',
            'tiff',
          ]
        : null,
    darwinOptions: const DarwinOptions(
      assetRepresentationMode: DarwinAssetRepresentationMode.current,
    ),
  );
}

Future<Uint8List> readPhoto(PlatformFile file) async {
  final length = await file.length();
  if (length != null && length > 128 * 1024 * 1024) {
    throw const FormatException('The selected photo exceeds 128 MiB.');
  }
  try {
    return await file.readAsBytes();
  } on Exception {
    throw const FormatException('The selected photo could not be read.');
  }
}

/// Editor-only thumbnail. Never allocate a drawing, layer or undo entry.
class ReferenceImage {
  const ReferenceImage(this.image, this.color, this.name);

  final ui.Image image;
  final Color color;
  final String name;

  static Future<ReferenceImage?> pick() async {
    final file = await choosePhoto(title: 'Add image reference');
    if (file == null) return null;
    return decode(await readPhoto(file), file.name);
  }

  static Future<ReferenceImage> decode(Uint8List bytes, String name) async {
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    final codec = await ui.instantiateImageCodecWithSize(
      buffer,
      getTargetSize: (w, h) {
        final scale = math.min(1.0, 640 / math.max(w, h));
        return ui.TargetImageSize(
          width: math.max(1, (w * scale).round()),
          height: math.max(1, (h * scale).round()),
        );
      },
    );
    try {
      final image = (await codec.getNextFrame()).image;
      try {
        return ReferenceImage(image, await _dominantColor(image), name);
      } catch (_) {
        image.dispose();
        rethrow;
      }
    } finally {
      codec.dispose();
    }
  }

  static Future<Color> _dominantColor(ui.Image image) async {
    final data = await image.toByteData(
      format: ui.ImageByteFormat.rawStraightRgba,
    );
    var color = const Color(0xff478fbb);
    if (data == null) return color;
    final weights = <int, int>{};
    var best = 0;
    for (var y = 0; y < image.height; y += math.max(1, image.height ~/ 72)) {
      for (var x = 0; x < image.width; x += math.max(1, image.width ~/ 72)) {
        final rgba = data.getUint32((y * image.width + x) * 4);
        final alpha = rgba & 255;
        if (alpha < 20) continue;
        final rgb = rgba >>> 8;
        final bin = rgb & 0xf0f0f0;
        final weight = weights[bin] = (weights[bin] ?? 0) + alpha;
        if (weight > best) {
          best = weight;
          color = Color(0xff000000 | rgb);
        }
      }
    }
    return color;
  }
}

Future<Sketch?> choosePhotoDrawing(
  BuildContext context,
  PlatformFile file,
) async {
  final selection = await _selectPhoto(context, file, 'Next');
  if (selection == null) return null;
  final (photo, area) = selection;
  final width = area.width, height = area.height;
  if (!context.mounted) return null;
  final maximum = maxPhotoPercent(width, height);
  final percent = await chooseResolution(
    context,
    width: width,
    height: height,
    minimum: math.min(maximum, (1600 / math.min(width, height)).ceilToDouble()),
    maximum: maximum,
    initial: maximum,
    dimensions: (value) => photoDimensions(width, height, value),
    importing: true,
  );
  if (percent == null || !context.mounted) return null;
  return _photoDrawing(
    await photo.cropped(area),
    file.name,
    width,
    height,
    percent,
  );
}

double maxPhotoPercent(int width, int height) =>
    math.min(100.0, Sketch.maxDimension * 100 / math.max(width, height));

(int, int) photoDimensions(int width, int height, double percent) {
  final ratio = math.min(percent, maxPhotoPercent(width, height)) / 100;
  return (
    (width * ratio).round().clamp(16, Sketch.maxDimension),
    (height * ratio).round().clamp(16, Sketch.maxDimension),
  );
}

Future<Sketch> photoDrawingBytes(
  Uint8List bytes,
  String name, {
  double percent = 100,
}) async {
  final (width, height) = await _photoSize(bytes);
  return _photoDrawing(bytes, name, width, height, percent);
}

Future<Sketch> _photoDrawing(
  Uint8List bytes,
  String name,
  int width,
  int height,
  double percent,
) async {
  final (w, h) = photoDimensions(width, height, percent);
  final doc = Sketch(width: w, height: h);
  await _insert(doc, bytes, name, width, height);
  doc.resetHistory();
  return doc;
}

Future<bool> importLayerPhotoBytes(
  Sketch doc,
  Uint8List bytes, {
  required String name,
}) {
  return _place(doc, bytes, name, _target(doc));
}

Future<bool> _place(
  Sketch doc,
  Uint8List bytes,
  String name,
  _Target target,
) async {
  _checkTarget(doc);
  final (width, height) = await _photoSize(bytes);
  if (_target(doc) != target) {
    throw const FormatException('The drawing changed. Import the photo again.');
  }
  return _insert(doc, bytes, name, width, height);
}

Future<(int, int)> _photoSize(Uint8List bytes) async {
  final photo = await ImportPhoto.open(bytes);
  return (photo.bounds.width, photo.bounds.height);
}

Future<bool> _insert(
  Sketch doc,
  Uint8List bytes,
  String name,
  int width,
  int height,
) async {
  final photo = PhotoLayer.fromMetadata({
    'width': width,
    'height': height,
    'imageBytes': bytes.length,
    'masks': <List<int>>[],
    'x': doc.width / 2,
    'y': doc.height / 2,
    'scale': math.min(1.0, math.min(doc.width / width, doc.height / height)),
    'angle': 0,
    'stretchX': 1,
    'stretchY': 1,
    'filtered': true,
  }, bytes);
  final title = name.trim();
  if (!await doc.insertPhotoLayer(
    title.isEmpty ? 'Imported image' : title,
    photo,
  )) {
    _checkTarget(doc);
    throw const FormatException('The drawing changed. Import the photo again.');
  }
  return true;
}
