import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';

import 'brush_catalog.dart';

typedef BrushSource = ({int width, int height, Uint8List coverage});

BrushSource? brushSource(LibraryBrush brush, {required bool grain}) {
  final pixels = grain ? brush.mask : brush.shapePixels;
  if (pixels == null) return null;
  return (
    width: grain ? brush.maskWidth : brush.shapeWidth,
    height: grain ? brush.maskHeight : brush.shapeHeight,
    coverage: pixels,
  );
}

void setBrushSource(
  LibraryBrush brush,
  BrushSource source, {
  required bool grain,
}) {
  if (grain) {
    brush.grainType = 'IMAGE';
    brush.mask = source.coverage;
    brush.maskWidth = source.width;
    brush.maskHeight = source.height;
  } else {
    brush.shape = 'IMAGE';
    brush.shapePixels = source.coverage;
    brush.shapeWidth = source.width;
    brush.shapeHeight = source.height;
  }
}

BrushSource rotateBrushSource(BrushSource source) {
  final w = source.height, h = source.width;
  final data = Uint8List(w * h);
  for (int y = 0; y < h; y++) {
    for (int x = 0; x < w; x++) {
      data[y * w + x] =
          source.coverage[(source.height - 1 - x) * source.width + y];
    }
  }
  return (width: w, height: h, coverage: data);
}

BrushSource invertBrushSource(BrushSource source) => (
  width: source.width,
  height: source.height,
  coverage: Uint8List.fromList([
    for (final value in source.coverage) 255 - value,
  ]),
);

Future<BrushSource?> pickBrushSource() async {
  final bytes = await pickSourceBytes();
  return bytes == null ? null : await decodeBrushSource(bytes);
}

Future<Uint8List?> pickSourceBytes() async {
  final picked = await FilePicker.pickFile(type: FileType.image);
  if (picked == null) return null;
  const limit = 16 * 1024 * 1024;
  if ((await picked.length() ?? 0) > limit) {
    throw const FormatException('Choose an image smaller than 16 MiB.');
  }
  final bytes = BytesBuilder(copy: false);
  await for (final chunk in picked.readAsByteStream()) {
    if (bytes.length + chunk.length > limit) {
      throw const FormatException('Choose an image smaller than 16 MiB.');
    }
    bytes.add(chunk);
  }
  return bytes.takeBytes();
}

Future<BrushSource> decodeBrushSource(
  Uint8List encoded, {
  bool whiteOnBlack = false,
  int maxSide = 16384,
}) async {
  final buffer = await ui.ImmutableBuffer.fromUint8List(encoded);
  try {
    final descriptor = await ui.ImageDescriptor.encoded(buffer);
    try {
      final w = descriptor.width, h = descriptor.height;
      if (w < 1 || h < 1 || w > maxSide || h > maxSide) {
        throw const FormatException('Unsupported image dimensions.');
      }
      var sample = 1;
      while (math.max(w, h) ~/ sample > 512) {
        sample *= 2;
      }
      final codec = await descriptor.instantiateCodec(
        targetWidth: math.max(1, w ~/ sample),
        targetHeight: math.max(1, h ~/ sample),
      );
      try {
        final image = (await codec.getNextFrame()).image;
        try {
          return await _fitSource(image, whiteOnBlack);
        } finally {
          image.dispose();
        }
      } finally {
        codec.dispose();
      }
    } finally {
      descriptor.dispose();
    }
  } finally {
    buffer.dispose();
  }
}

Future<BrushSource> _fitSource(ui.Image image, bool whiteOnBlack) async {
  const edge = 256;
  final raw = (await image.toByteData(
    format: ui.ImageByteFormat.rawStraightRgba,
  ))!;
  var useAlpha = false;
  for (int i = 3; i < raw.lengthInBytes; i += 4) {
    if (raw.getUint8(i) != 255) {
      useAlpha = true;
      break;
    }
  }
  final scale = edge / math.max(image.width, image.height);
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder).drawImageRect(
    image,
    ui.Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
    ui.Rect.fromCenter(
      center: const ui.Offset(128, 128),
      width: image.width * scale,
      height: image.height * scale,
    ),
    ui.Paint()..filterQuality = ui.FilterQuality.low,
  );
  final picture = recorder.endRecording();
  try {
    final fitted = await picture.toImage(edge, edge);
    try {
      final rgba = (await fitted.toByteData(
        format: ui.ImageByteFormat.rawStraightRgba,
      ))!;
      final data = Uint8List(edge * edge);
      for (int i = 0; i < data.length; i++) {
        final j = i * 4, a = rgba.getUint8(j + 3);
        data[i] = useAlpha && !whiteOnBlack
            ? a
            : ((rgba.getUint8(j) * 54 +
                          rgba.getUint8(j + 1) * 183 +
                          rgba.getUint8(j + 2) * 19) ~/
                      256) *
                  a ~/
                  255;
      }
      return (width: edge, height: edge, coverage: data);
    } finally {
      fitted.dispose();
    }
  } finally {
    picture.dispose();
  }
}

final _encodedTextures = Expando<String>();
String encodeTexture(BrushSource source) =>
    _encodedTextures[source.coverage] ??= base64Encode(source.coverage);
