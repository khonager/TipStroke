import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';

import 'photo_layer.dart';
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

Future<bool> importLayerPhoto(Sketch doc) async {
  _checkTarget(doc);
  final target = _target(doc);
  final file = await FilePicker.pickFile(
    dialogTitle: 'Import photo',
    type: FileType.image,
    darwinOptions: const DarwinOptions(
      assetRepresentationMode: DarwinAssetRepresentationMode.current,
    ),
  );
  if (file == null) return false;
  final Uint8List bytes;
  try {
    bytes = await file.readAsBytes();
  } on Exception {
    throw const FormatException('The selected photo could not be read.');
  }
  return _place(doc, bytes, file.name, target);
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
  ui.ImmutableBuffer? buffer;
  ui.ImageDescriptor? descriptor;
  late final int width, height;
  try {
    buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    descriptor = await ui.ImageDescriptor.encoded(buffer);
    width = descriptor.width;
    height = descriptor.height;
  } on Exception {
    throw const FormatException('This file could not be opened as an image.');
  } finally {
    descriptor?.dispose();
    buffer?.dispose();
  }
  if (_target(doc) != target) {
    throw const FormatException('The drawing changed. Import the photo again.');
  }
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
