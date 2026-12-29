import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// Local replay steps keep their stable names. Older steps and interchange
/// files are plain JSON. Each new step can be decoded independently.
Uint8List packProgressManifest(Uint8List json) {
  if (json.length > 32 * 1024 * 1024) return json;
  final packed = zlib.encode(json);
  return packed.length < json.length ? Uint8List.fromList(packed) : json;
}

Uint8List progressJson(Uint8List data) {
  if (data.isEmpty || data.first != 0x78) return data;
  final output = _ManifestSink();
  try {
    zlib.decoder.startChunkedConversion(output)
      ..add(data)
      ..close();
  } on Exception {
    throw const FormatException('Damaged drawing progress step.');
  }
  return output.bytes.takeBytes();
}

class _ManifestSink implements Sink<List<int>> {
  final bytes = BytesBuilder(copy: false);
  @override
  void add(List<int> data) {
    if (bytes.length + data.length > 32 * 1024 * 1024) {
      throw const FormatException('Drawing progress step too large.');
    }
    bytes.add(data);
  }

  @override
  void close() {}
}

Map<String, dynamic> decodeProgressManifest(Uint8List data) {
  final map = jsonDecode(utf8.decode(progressJson(data)));
  if (map is! Map<String, dynamic> ||
      map['format'] != 'tipstroke.tiles' ||
      map['version'] != 1 ||
      map['revision'] is! String) {
    throw const FormatException('Invalid drawing progress manifest.');
  }
  return map;
}
