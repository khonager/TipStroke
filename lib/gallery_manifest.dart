import 'dart:io';
import 'dart:math';

import 'page_orientation.dart';

/// Read only the bounded header and footer. The cached PNG may still belong
/// to an earlier orientation, size or save.
Future<({String revision, double? ratio})> galleryManifest(File file) async {
  final source = await file.exists() ? file : File('${file.path}.previous');
  if (source != file && !await source.exists()) {
    return (revision: '', ratio: null);
  }
  final input = await source.open();
  try {
    final prefix = String.fromCharCodes(await input.read(512));
    var revision = RegExp(r'"revision":"([0-9a-f]{24})"')
        .firstMatch(prefix)?[1];
    if (revision == null) {
      final stat = await source.stat();
      revision = 'legacy-${stat.size}-${stat.modified.microsecondsSinceEpoch}';
    }
    final size = RegExp(r'"width":(\d+),"height":(\d+)').firstMatch(prefix);
    final w = int.tryParse(size?[1] ?? '') ?? 0;
    final h = int.tryParse(size?[2] ?? '') ?? 0;
    if (w <= 0 || h <= 0) return (revision: revision, ratio: null);
    var footer = prefix;
    if (prefix.length == 512) {
      await input.setPosition(max(0, await input.length() - 256));
      footer = String.fromCharCodes(await input.read(256));
    }
    final rotated = PageOrientation.fromFooter(footer)?.isOdd ?? false;
    return (revision: revision, ratio: rotated ? h / w : w / h);
  } finally {
    await input.close();
  }
}
