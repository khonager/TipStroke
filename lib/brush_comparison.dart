import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Offset;

import 'package:archive/archive.dart';
import 'package:image/image.dart' as img;
import 'package:flutter/foundation.dart' show compute;

import 'brush_catalog.dart';
import 'imported_sources.dart';
import 'sketch.dart';

const comparisonLimit = 5 * 1024 * 1024;
const _width = 1344, _height = 334, _band = 144;
typedef ReportData = Map<String, dynamic>;
typedef ComparisonInput = ({int index, ReportData package});
typedef ComparisonRow = ({ReportData data, Uint8List jpeg});

int? _memory() {
  try {
    return ProcessInfo.currentRss;
  } catch (_) {
    return null;
  }
}

ReportData timingStats(Iterable<int> values) {
  final times = values.toList()..sort();
  if (times.isEmpty) return {'n': 0, 'medianUs': null, 'p95Us': null};
  final i = times.length ~/ 2;
  return {
    'n': times.length,
    'medianUs': ((times[i] + times[(times.length - 1) ~/ 2]) / 2).round(),
    'p95Us': times[(.95 * times.length).ceil() - 1],
  };
}

Sketch _blank(LibraryBrush tip, int w, int h, int size) =>
    Sketch(width: w, height: h)
      ..retainLastStroke = true
      ..tool = DrawingTool.pen
      ..libraryBrush = tip
      ..color = 0xffff3030
      ..size = size.toDouble();

// Only the CPU engine is timed here. Keep timing, image export and live
// Flutter frame telemetry separate. A fresh blank layer avoids early-outs.
ReportData _measure(LibraryBrush b, int size) {
  final steps = <int>[], strokes = <int>[], renders = <int>[];
  final limit = Stopwatch()..start();
  final watch = Stopwatch();
  int painted = 0;
  final path = [
    for (int i = 0; i < 24; i++)
      Offset(60 + 264 * i / 23, 80 + 25 * math.sin(2 * math.pi * i / 23)),
  ];
  final pressure = [
    for (int i = 0; i < 24; i++) .25 + .75 * math.sin(math.pi * i / 23),
  ];
  final pixels = Uint32List(384 * 160);
  final startRss = _memory();
  int? high = startRss;
  for (int pass = 0; pass <= 20; pass++) {
    if (pass > 1 && limit.elapsedMilliseconds > 1500) break;
    final doc = _blank(b, 384, 160, size);
    final frame = <int>[];
    var changed = false;
    for (int i = 0; i < 24; i += 2) {
      watch
        ..reset()
        ..start();
      if (i == 0) {
        doc.start(path[i], pressure[i], 0, 0);
      } else {
        doc.extend(path[i], pressure[i], 0, 0);
      }
      doc.extend(path[i + 1], pressure[i + 1], 0, 0);
      if (i == 22) changed = doc.finish();
      watch.stop();
      frame.add(watch.elapsedMicroseconds);
    }
    watch
      ..reset()
      ..start();
    for (int y = 0; y < 160; y++) {
      for (int x = 0; x < 384; x++) {
        pixels[y * 384 + x] = doc.compositePixel(x, y);
      }
    }
    watch.stop();
    if (pass > 0) {
      if (changed) painted++;
      renders.add(watch.elapsedMicroseconds);
      steps.addAll(frame);
      strokes.add(frame.reduce((a, b) => a + b));
    }
    final mem = _memory();
    if (mem != null) high = math.max(high ?? 0, mem);
  }
  return {
    'inputBatch': timingStats(steps),
    'stroke': timingStats(strokes),
    'composite': timingStats(renders),
    'paintedPasses': painted,
    'budgetLimited': strokes.length < 20,
    'rssStartBytes': startRss,
    'rssHighestSampleBytes': high,
  };
}

void _label(img.Image image, String label, int x, int y) {
  img.drawString(
    image,
    label,
    font: img.arial24,
    x: x,
    y: y,
    color: img.ColorRgb8(240, 243, 250),
  );
}

ComparisonRow compareTip(ComparisonInput input) {
  final b = LibraryBrush.fromPackage(input.package);
  final size = b.pixelMode == null ? 84 : 16;
  final configured = b.size;
  final params = <String, dynamic>{
    'style': b.style.name,
    'accentArgb': b.studio.accent,
    'accentMix': b.studio.mix,
    'accentInput': b.studio.input.name,
    'configuredSize': configured,
    'testSize': size,
    'spacing': b.spacing,
    'opacity': b.opacity,
    'hardness': b.hardness,
    'flow': b.flow,
    'stabilization': b.stabilization,
    'widthMin': b.minWidth,
    'opacityMin': b.minOpacity,
    'widthExponent': b.widthExponent,
    'opacityExponent': b.opacityExponent,
    'grainDepth': b.grainDepth,
    'grainScale': b.grainScale,
    'blend': b.stampBlend.storage,
    if (b.dynamics != null) ...{
      'transfer': b.transfer,
      if (b.source['importDiagnostics'] != null)
        'importDiagnostics': b.source['importDiagnostics'],
      'grainBlend': maskModes[b.grainMode],
      if (b.secondary case final second?)
        'secondary': {
          'independentSpacing': b.independentMask,
          'combine': maskModes[b.combineMode],
          if (second.source['importDiagnostics'] != null)
            'importDiagnostics': second.source['importDiagnostics'],
          'shape': sourceStatus(second, false),
          'grain': sourceStatus(second, true),
          'grainBlend': maskModes[second.grainMode],
          'size': second.size,
          'spacing': second.spacing,
          'dynamics': second.dynamics!.package,
        },
    },
    'luminance': b.luminanceBlend,
    if (b.linearEmission) 'linearEmission': true,
    if (b.dynamics != null) 'dynamics': b.dynamics!.package,
    for (final g in [false, true])
      if (sourceReference(b, g) != null)
        g ? 'grain' : 'shape': {
          'ref': sourceReference(b, g),
          'status': sourceStatus(b, g),
        },
  };
  final measured = _measure(b, size);
  final sheet = img.Image(width: _width, height: _height)
    ..clear(img.ColorRgb8(31, 36, 46));
  final display = b.name.runes
      .take(30)
      .map((r) => r >= 32 && r <= 126 ? String.fromCharCode(r) : '?')
      .join();
  _label(sheet, '#${input.index}  $display', 10, 7);
  _label(sheet, '$size px', 520, 7);
  _label(
    sheet,
    'Tap   /   25%   /   60%   /   100%   /   Pressure curve',
    660,
    7,
  );
  int count = 0, painted = 0;
  // Independent canvases keep an unusually wide spray out of adjacent tests.
  int left = 0;
  for (final (k, w) in [144, 284, 284, 284, 348].indexed) {
    final s = _blank(b, w, _band, size);
    final samples = k == 0 ? 1 : 1 + w - 144;
    for (int i = 0; i < samples; i++) {
      final t = samples == 1 ? 0.0 : i / (samples - 1);
      final p = k == 4
          ? .25 + .75 * math.sin(math.pi * t)
          : [1.0, .25, .6, 1.0][k];
      final point = Offset(
        72 + i.toDouble(),
        72 + (k == 4 ? 20 * math.sin(t * math.pi * 2) : 0),
      );
      if (i == 0) {
        s.start(point, p, 0, 0, colorSeed: k);
      } else {
        s.extend(point, p, 0, 0);
      }
      count++;
    }
    s.finish();
    for (int y = 0; y < _band; y++) {
      for (int x = 0; x < w; x++) {
        final ink = s.read(x, y);
        if (ink >>> 24 != 0) painted++;
        for (int band = 0; band < 2; band++) {
          final c = Sketch.blend(band == 0 ? 0xffffffff : 0xff161621, ink, 1);
          sheet.setPixelRgb(
            left + x,
            46 + band * _band + y,
            (c >> 16) & 255,
            (c >> 8) & 255,
            c & 255,
          );
        }
      }
    }
    left += w;
  }
  return (
    data: <String, dynamic>{
      'index': input.index,
      'name': b.name,
      'parameters': params,
      'visualSamples': count,
      'paintedPixels': painted,
      ...measured,
    },
    jpeg: img.encodeJpg(sheet, quality: 92),
  );
}

Uint8List _page(List<Uint8List> images) {
  final sheet = img.Image(width: _width, height: _height * images.length);
  for (final (i, bytes) in images.indexed) {
    img.compositeImage(sheet, img.decodeJpg(bytes)!, dstY: i * _height);
  }
  return img.encodeJpg(sheet, quality: 91);
}

const _method =
    'Sketch CPU raster · 384 × 160 · 24 inputs per stroke · 2 inputs per simulated frame. One warm-up, up to 20 measured passes per tip (1.5 s soft budget). Stroke sums engine calls including finish. Composite reads the whole painted viewport. Neither includes encoding or GPU presentation. RSS samples cover the process. UI frame timings cover the progress dialog only. Small samples give an unstable p95.';
const _visual =
    'Separate visual check · 1344 × 334 · red #FF3030 on white and dark paper · full tap, 25%, 60%, 100%, then a 25–100–25% sine sweep. Zero tilt, one input per horizontal pixel. Wide scatter may clip. Numeric labels match the complete UTF-8 names in the report.';

String _time(ReportData stat) {
  if (stat['n'] == 0) return 'n/a';
  return "${stat['medianUs']}/${stat['p95Us']} µs (n=${stat['n']})";
}

String comparisonText(ReportData meta, List<ReportData> rows) {
  final out = StringBuffer()
    ..writeln("TipStroke · ${meta['scope']} · ${rows.length} tips")
    ..writeln("${meta['device']} · ${meta['build']} · ${meta['display']}")
    ..writeln(_method)
    ..writeln(_visual)
    ..writeln('Median / p95 in microseconds')
    ..writeln("Progress UI frames ${_time(meta['uiFrame'])}");
  for (final r in rows) {
    out
      ..writeln()
      ..writeln("#${r['index']}  ${r['name']}");
    if (r['error'] != null) {
      out.writeln(r['error']);
      continue;
    }
    out
      ..writeln(
        "${r['parameters']['testSize']} px · Input batch ${_time(r['inputBatch'])} · Stroke ${_time(r['stroke'])} · Composite ${_time(r['composite'])}",
      )
      ..writeln(
        "Painted passes ${r['paintedPasses']} · Highest process RSS sample ${r['rssHighestSampleBytes'] == null ? 'unavailable' : '${(r['rssHighestSampleBytes'] / 1048576).round()} MiB'}",
      );
    if (r['budgetLimited'] == true) out.writeln('Time budget reached.');
    if (r['paintedPixels'] == 0 || r['paintedPasses'] == 0)
      out.writeln(
        'No paint detected in at least one test. Check this tip separately.',
      );
  }
  if (meta['sourceChecklist'] case final String checklist) {
    out
      ..writeln()
      ..writeln(checklist);
  }
  return out.toString();
}

Uint8List _zip(Map<String, Uint8List> files) {
  final archive = Archive();
  for (final entry in files.entries) {
    archive.addFile(
      ArchiveFile.bytes(entry.key, entry.value)
        ..compression = CompressionType.none,
    );
  }
  return ZipEncoder().encodeBytes(archive);
}

class BrushReport {
  BrushReport(this.folder);
  final Directory folder;
  final rows = <ReportData>[];
  final pages = <String>[], bundles = <String>[];
  final _paths = <String>[];
  final _pending = <Uint8List>[];
  String summary = '';
  static const report = 'Brush report.txt';
  Future<void> _write(String name, Uint8List data) async {
    await File('${folder.path}/$name').writeAsBytes(data);
    _paths.add(name);
  }

  Future<void> add(ComparisonRow result) async {
    rows.add(result.data);
    await _write("tips/${result.data['index']}.jpg", result.jpeg);
    _pending.add(result.jpeg);
    if (_pending.length == 5) await flush();
  }

  Future<void> flush() async {
    if (_pending.isEmpty) return;
    final name = 'Sheet ${pages.length + 1}.jpg';
    await _write(name, await compute(_page, _pending));
    _pending.clear();
    pages.add(name);
  }

  Future<void> finish(ReportData meta, bool Function() cancelled) async {
    await flush();
    summary = comparisonText(meta, rows);
    final common = {
      report: utf8.encode(summary),
      'measurements.json': utf8.encode(
        jsonEncode({
          'version': 1,
          'method': _method,
          'visual': _visual,
          ...meta,
          'tips': rows,
        }),
      ),
    };
    await File('${folder.path}/$report').writeAsBytes(common[report]!);
    final reserve = common.values.fold<int>(65536, (v, b) => v + b.length);
    var size = reserve;
    final part = {...common};
    Future<void> save() async {
      final bytes = await compute(_zip, part);
      if (bytes.length >= comparisonLimit)
        throw const FormatException(
          'Report exceeds 5 MiB. Choose a smaller group.',
        );
      final name = 'Brush comparison ${bundles.length + 1}.zip';
      await File('${folder.path}/$name').writeAsBytes(bytes);
      bundles.add(name);
      part
        ..clear()
        ..addAll(common);
      size = reserve;
    }

    for (final path in _paths) {
      if (cancelled()) return;
      final bytes = await File('${folder.path}/$path').readAsBytes();
      if (size + bytes.length > comparisonLimit && part.length > common.length)
        await save();
      part[path] = bytes;
      size += bytes.length;
    }
    if (!cancelled()) await save();
  }
}
