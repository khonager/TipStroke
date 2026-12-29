part of 'vector_editor.dart';

Future<String> readSvgBytes(Stream<List<int>> stream) async {
  final bytes = BytesBuilder(copy: false);
  await for (final part in stream) {
    if (bytes.length + part.length > VectorSource.maxLength) {
      throw const FormatException('Choose an SVG up to 4 MB.');
    }
    bytes.add(part);
  }
  return utf8.decode(bytes.takeBytes());
}

Future<({String name, String svg})?> pickSvgFile() async {
  final file = await FilePicker.pickFile(type: FileType.any);
  if (file == null) return null;
  return (name: file.name, svg: await readSvgBytes(file.readAsByteStream()));
}
