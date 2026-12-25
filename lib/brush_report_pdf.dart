import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show compute;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

const brushPdfLimit = 4500000;
typedef _Data = Map<String, dynamic>;
typedef _Volume = ({
  List<_Data> tips,
  _Data meta,
  String path,
  int part,
  int total,
});

/// Each JPEG is included once, directly from the benchmark. Bound the work
/// per isolate. Check actual encoded size too, since checklist lengths vary.
Future<List<String>> writeBrushPdfs(
  Directory folder,
  List<_Data> tips,
  _Data meta,
  bool Function() cancelled,
) async {
  final volumes = <List<_Data>>[];
  var bytes = 0;
  for (final tip in tips) {
    if (cancelled()) return [];
    final size = tip['error'] != null
        ? 0
        : await File('${folder.path}/tips/${tip["index"]}.jpg').length();
    if (volumes.isEmpty ||
        bytes + size > 4180000 ||
        volumes.last.length >= 60) {
      volumes.add([]);
      bytes = 0;
    }
    volumes.last.add(tip);
    bytes += size;
  }
  final names = <String>[];
  for (int i = 0; i < volumes.length;) {
    if (cancelled()) return [];
    final group = volumes[i];
    final data = await compute(_pdf, (
      tips: group,
      meta: meta,
      path: folder.path,
      part: i + 1,
      total: volumes.length,
    ), debugLabel: 'Brush PDF');
    if (cancelled()) return [];
    if (data.length >= brushPdfLimit) {
      if (group.length == 1)
        throw const FormatException('Choose a smaller report.');
      final split = group.length ~/ 2;
      volumes[i] = group.sublist(0, split);
      volumes.insert(i + 1, group.sublist(split));
      // Regenerate earlier volume labels using the new total.
      names.clear();
      i = 0;
      continue;
    }
    final suffix = volumes.length == 1 ? '' : ' ${i + 1} of ${volumes.length}';
    final name = 'Brush report$suffix.pdf';
    await File('${folder.path}/$name').writeAsBytes(data);
    names.add(name);
    i++;
  }
  return names;
}

const _ink = PdfColor.fromInt(0xff202838);
const _muted = PdfColor.fromInt(0xff465467);
const _accent = PdfColor.fromInt(0xffad392c);
const _pale = PdfColor.fromInt(0xffedf1f6);

String _clean(Object? value) =>
    value.toString().replaceAll(RegExp(r'[\x00-\x1f\x7f]'), ' ');
String _ms(int us) => (us / 1000).toStringAsFixed(2);
String _timing(Map? stat) => stat == null || stat['n'] == 0
    ? 'n/a'
    : '${_ms(stat["medianUs"])} / ${_ms(stat["p95Us"])}';

Future<Uint8List> _pdf(_Volume v) async {
  final doc = pw.Document(title: 'TipStroke brush report', author: 'TipStroke');
  final m = v.meta;
  final group = _clean(m['scope'] ?? 'Brushes');
  final label = v.total == 1
      ? 'TIPSTROKE   /   BRUSH REPORT'
      : 'TIPSTROKE   /   BRUSH REPORT     ·     PART ${v.part} OF ${v.total}';
  pw.Widget line(
    String value, {
    double size = 10,
    bool bold = false,
    PdfColor color = _ink,
  }) => pw.SizedBox(
    height: size * 1.25,
    child: pw.FittedBox(
      fit: pw.BoxFit.scaleDown,
      alignment: pw.Alignment.centerLeft,
      child: pw.Text(
        _clean(value),
        maxLines: 1,
        style: pw.TextStyle(
          fontSize: size,
          color: color,
          fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
        ),
      ),
    ),
  );
  pw.Widget gap(double h) => pw.SizedBox(height: h);
  void page(String title, String sub, List<pw.Widget> body) {
    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.symmetric(horizontal: 32, vertical: 26),
        build: (context) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          children: [
            line(label, color: _accent, bold: true, size: 10),
            gap(6),
            line(title, size: 22, bold: true),
            gap(4),
            line(sub, color: _muted),
            gap(12),
            ...body,
            pw.Spacer(),
            pw.Divider(color: _pale),
            pw.Row(
              children: [
                pw.Expanded(child: line(group, color: _muted, size: 9)),
                line('Page ${context.pageNumber}', size: 9, color: _muted),
              ],
            ),
          ],
        ),
      ),
    );
  }

  pw.Widget row(List<String> cells, int index) {
    final heading = index < 0;
    return pw.Container(
      height: 23,
      padding: const pw.EdgeInsets.symmetric(horizontal: 6),
      color: heading
          ? _ink
          : index.isEven
          ? _pale
          : PdfColors.white,
      child: pw.Row(
        children: [
          for (final (n, s) in cells.indexed)
            pw.Expanded(
              flex: [35, 9, 19, 19, 18][n],
              child: pw.Padding(
                padding: const pw.EdgeInsets.only(right: 4),
                child: line(
                  s,
                  size: 9,
                  bold: heading || n == 0,
                  color: heading ? PdfColors.white : _ink,
                ),
              ),
            ),
        ],
      ),
    );
  }

  final rss = v.tips
      .map((r) => r['rssHighestSampleBytes'])
      .whereType<int>()
      .fold(0, math.max);
  final runs = v.tips.fold<int>(
    0,
    (a, r) => a + ((r['stroke']?['n'] ?? 0) as int),
  );
  final painted = v.tips.fold<int>(
    0,
    (a, r) => a + ((r['paintedPasses'] ?? 0) as int),
  );
  final limited = v.tips.where((r) => r['budgetLimited'] == true).length;
  for (int start = 0; start < v.tips.length; start += 21) {
    final tips = v.tips.skip(start).take(21);
    page('Brush timings', '${v.tips.length} tips in this report   /   $group', [
      line(
        '${m["device"]}    ·    ${m["display"]}    ·    ${m["build"]}',
        bold: true,
      ),
      gap(5),
      line(
        '${m["backend"]}   /   384 × 160 px   /   24 inputs per stroke   /   2 per batch',
        color: _muted,
      ),
      gap(14),
      line('Median / p95 in milliseconds', size: 13, bold: true),
      gap(7),
      row(['Tip', 'Runs', 'Input batch', 'Stroke', 'Composite'], -1),
      for (final (n, r) in tips.indexed)
        row([
          '${r["index"]}.  ${r["name"]}',
          r['error'] != null
              ? 'Error'
              : '${r["stroke"]["n"]}${r["budgetLimited"] == true ? "*" : ""}',
          for (final k in ['inputBatch', 'stroke', 'composite']) _timing(r[k]),
        ], n),
      gap(12),
      line(
        'One warm-up, then up to 20 strokes per tip. * Soft 1.5 s limit reached. Small samples make p95 less reliable.',
        size: 9,
        color: _muted,
      ),
      gap(4),
      line(
        'Stroke includes finish. Composite reads the viewport separately. Encoding and screen presentation are excluded.',
        size: 9,
        color: _muted,
      ),
      gap(4),
      line(
        '$painted of $runs runs painted   /   $limited tips at budget   /   Peak process RSS sample ${rss == 0 ? "unavailable" : "${(rss / 1048576).toStringAsFixed(1)} MiB"}   /   12 batches per run',
        size: 9,
        color: _muted,
      ),
      gap(4),
      line(
        'Progress UI only   /   ${_timing(m["uiFrame"])} ms   /   ${m["uiFrame"]?["n"] ?? 0} frames. These timings do not measure stylus latency.',
        size: 9,
        color: _muted,
      ),
    ]);
  }
  for (int start = 0; start < v.tips.length; start += 3) {
    final body = <pw.Widget>[];
    for (final r in v.tips.skip(start).take(3)) {
      body.add(line('${r["index"]}.  ${r["name"]}', size: 13, bold: true));
      body.add(gap(4));
      if (r['error'] != null) {
        body.add(line(r['error'], color: _accent));
        body.add(gap(18));
        continue;
      }
      final p = r['parameters'] as Map;
      final jpeg = await File('${v.path}/tips/${r["index"]}.jpg').readAsBytes();
      String fmt(String k) => (p[k] as num).toStringAsFixed(2);
      final dynamics = p['dynamics'] as Map?;
      final accent = (p['accentArgb'] as int)
          .toRadixString(16)
          .padLeft(8, '0')
          .substring(2)
          .toUpperCase();
      final effects = [
        if (dynamics != null)
          for (final e in dynamics.entries)
            if (e.value is num && e.value != 0 && e.key != 'count')
              '${e.key} ${(e.value as num).toStringAsFixed(2)}',
      ];
      body.addAll([
        pw.Image(pw.MemoryImage(jpeg), height: 132, fit: pw.BoxFit.contain),
        gap(5),
        line(
          '${p["testSize"]} px    /    ${p["style"]}    /    ${p["blend"]}    /    Spacing ${(p["spacing"] as num).toStringAsFixed(3)}    /    Opacity ${fmt("opacity")}    /    Flow ${fmt("flow")}    /    Grain depth ${fmt("grainDepth")}    /    Accent #$accent',
          size: 9,
          bold: true,
        ),
        gap(3),
        line(
          [
            for (final k in ['shape', 'grain'])
              if (p[k] != null) '${p[k]["ref"]} (${p[k]["status"]})',
            '${r["visualSamples"]} inputs',
            if (r['paintedPixels'] == 0) 'No paint detected',
          ].join('    /    '),
          size: 9,
          color: _muted,
        ),
        gap(3),
        line(
          effects.isEmpty
              ? 'No additional stamp variation'
              : effects.join('   /   '),
          size: 9,
          color: _muted,
        ),
        gap(16),
      ]);
    }
    page(
      'Stroke samples',
      'Red #FF3030 on white and dark paper   /   Tap, 25%, 60%, 100%, then a pressure sweep   /   Zero tilt',
      body,
    );
  }
  if (m['sourceChecklist'] case final String checklist) {
    final lines = <String>[];
    for (final raw in checklist.split('\n').skip(1)) {
      var text = raw.trim();
      if (text.isEmpty) continue;
      while (text.length > 95) {
        final space = text.lastIndexOf(' ', 95);
        final split = space < 40 ? 95 : space;
        lines.add(text.substring(0, split));
        text = text.substring(split).trimLeft();
      }
      if (text.isNotEmpty) lines.add(text);
    }
    for (int i = 0; i < lines.length; i += 42) {
      page(
        'Source checklist',
        'All selected tips   /   Shared sources appear once. Keep original masks and use only authorized replacements.',
        [
          for (final s in lines.sublist(i, math.min(lines.length, i + 42)))
            pw.Container(
              height: 16,
              padding: const pw.EdgeInsets.only(left: 5, right: 4),
              color: s.startsWith('[ ]') ? _pale : PdfColors.white,
              child: line(s, bold: s.startsWith('[ ]'), size: 9),
            ),
        ],
      );
    }
  }
  return doc.save();
}
