import 'dart:async';
import 'dart:io';
import 'dart:ui' show FrameTiming;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart' show XFile;

import 'brush_catalog.dart';
import 'brush_comparison.dart';
import 'brush_report_pdf.dart';
import 'brush_preferences.dart';
import 'export_destination.dart';
import 'imported_sources.dart';

Future<void> showBrushComparison(
  BuildContext context,
  BrushPreferences shelf,
  LibraryBrush selected,
  String group,
) {
  final all = shelf.brushesIn(null);
  final members = group.isEmpty
      ? <LibraryBrush>[]
      : shelf.brushesIn(BrushPreferences.categorySection(group));
  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => BrushComparisonDialog(
      scopes: {
        if (members.isNotEmpty) 'Group · $group': members,
        'Tip · ${selected.name}': [selected],
        'All visible tips': all,
      },
    ),
  );
}

class BrushComparisonDialog extends StatefulWidget {
  const BrushComparisonDialog({super.key, required this.scopes});
  final Map<String, List<LibraryBrush>> scopes;
  @override
  State<BrushComparisonDialog> createState() => _ComparisonState();
}

Future<String> _device() async {
  try {
    final name = await const MethodChannel('dev.tipstroke/media')
        .invokeMethod<String>('diagnosticDevice')
        .timeout(const Duration(seconds: 2));
    if (name != null) return name;
  } on PlatformException catch (_) {
  } on MissingPluginException catch (_) {
  } on TimeoutException catch (_) {}
  return '${Platform.operatingSystem} · ${Platform.operatingSystemVersion}';
}

Future<void> _clean(Directory? folder) async {
  if (folder == null) return;
  try {
    await folder.delete(recursive: true);
  } on FileSystemException catch (_) {}
}

class _ComparisonState extends State<BrushComparisonDialog>
    with WidgetsBindingObserver {
  late String scope = widget.scopes.keys.first;
  List<LibraryBrush> get tips => widget.scopes[scope]!;
  bool testing = false, exporting = false, cancel = false;
  String? error, receipt;
  final saved = <String>{};
  BrushReport? report;
  List<String> pdfs = const [];
  String selected = '', status = '';
  int completed = 0, page = 0;
  bool get busy => testing || exporting;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    cancel = true;
    if (!exporting) unawaited(_clean(report?.folder));
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (testing &&
        (state == AppLifecycleState.paused ||
            state == AppLifecycleState.hidden)) {
      cancel = true;
    }
  }

  Future<void> run() async {
    final view = View.of(context);
    final resolution = view.physicalSize;
    final display =
        '${resolution.width.round()} × ${resolution.height.round()} px · DPR ${view.devicePixelRatio.toStringAsFixed(2)}';
    final frames = <int>[];
    void timing(List<FrameTiming> batch) {
      for (final f in batch) {
        if (frames.length < 4096) frames.add(f.totalSpan.inMicroseconds);
      }
    }

    var listening = false;
    final binding = WidgetsBinding.instance;
    final old = report;
    setState(() {
      testing = true;
      cancel = false;
      report = null;
      error = null;
      completed = page = 0;
      status = 'Preparing…';
    });
    Directory? dir;
    try {
      await _clean(old?.folder);
      final device = await _device();
      if (cancel) return;
      dir = await Directory.systemTemp.createTemp('tipstroke-comparison-');
      await Directory('${dir.path}/tips').create();
      final result = BrushReport(dir);
      if (cancel) return;
      binding.addTimingsCallback(timing);
      listening = true;
      for (final (i, tip) in tips.indexed) {
        if (cancel) return;
        setState(() => status = tip.name);
        final input = (index: i + 1, package: tip.package());
        ComparisonRow row;
        try {
          row = await compute(
            compareTip,
            input,
            debugLabel: 'Brush comparison',
          );
        } catch (_) {
          if (cancel) return;
          result.rows.add({
            'index': i + 1,
            'name': tip.name,
            'error': 'Could not render this tip.',
          });
          setState(() => completed++);
          continue;
        }
        if (cancel) return;
        await result.add(row);
        if (cancel) return;
        setState(() => completed++);
      }
      if (cancel) return;
      setState(() => status = 'Preparing files…');
      final meta = <String, dynamic>{
        'scope': scope,
        if (tips.any(
          (t) =>
              sourceReference(t, false) != null ||
              sourceReference(t, true) != null,
        ))
          'sourceChecklist': sourceChecklist(tips)
              .replaceFirst('across the library', 'in this comparison'),
        'device': device,
        'display': display,
        'backend': 'TipStroke Sketch CPU raster',
        'build': kReleaseMode
            ? 'release'
            : kProfileMode
            ? 'profile'
            : 'debug',
        'uiFrame': timingStats(frames),
        'canvasPx': [384, 160],
        'previewPx': [1344, 334],
        'warmups': 1,
        'inputsPerStroke': 24,
        'inputsPerBatch': 2,
        'pressureSteps': [.25, .6, 1.0],
        'tiltRadians': 0,
        'color': '#FF3030',
      };
      await result.finish(meta, () => cancel);
      if (cancel) return;
      setState(() => status = 'Preparing PDF…');
      try {
        pdfs = await writeBrushPdfs(dir, result.rows, meta, () => cancel);
      } catch (_) {
        // JPEG and text exports stay available even if PDF encoding fails.
        pdfs = const [];
      }
      if (cancel) return;
      setState(() {
        report = result;
        selected = pdfs.firstOrNull ?? BrushReport.report;
        if (pdfs.isEmpty) error = 'Could not create a PDF. Share the text report and individual JPEG sheets instead.';
        if (result.pages.isEmpty)
          error = 'No previews were produced. See the report for errors.';
      });
      dir = null;
    } catch (e) {
      if (mounted) error = e is FormatException ? e.message : 'Could not prepare the comparison. Check free space or try fewer tips.';
    } finally {
      if (listening) binding.removeTimingsCallback(timing);
      await _clean(dir);
      if (mounted)
        setState(() {
          testing = false;
          if (cancel) error = 'Run stopped. Incomplete results were discarded.';
        });
    }
  }

  Future<void> send(ExportDestination dest) async {
    final folder = report!.folder;
    setState(() {
      exporting = true;
      receipt = null;
      error = null;
    });
    final verify = dest == ExportDestination.files &&
        defaultTargetPlatform == TargetPlatform.android;
    int? verifiedBytes;
    try {
      final zip = selected.endsWith('.zip');
      final pdf = selected.endsWith('.pdf');
      final share = dest == ExportDestination.share;
      final name = selected;
      final bundles = pdf ? pdfs : report!.bundles;
      final bool ok;
      final mime = pdf
          ? 'application/pdf'
          : zip
          ? 'application/zip'
          : name.endsWith('.jpg')
          ? 'image/jpeg'
          : 'text/plain';
      final file = File('${folder.path}/$name');
      if (verify) {
        verifiedBytes = await file.length();
        if (verifiedBytes <= 0) throw const FileSystemException();
        if (!mounted) return;
        ok = await deliverExportFile(
          context,
          dest,
          file,
          name,
          mime,
          verifyAndroidBytes: verifiedBytes,
        );
      } else if (share && zip) {
        ok = await shareExportFiles(context, [
          for (final path in bundles)
            XFile('${folder.path}/$path', mimeType: 'application/zip'),
        ]);
      } else {
        final bytes = await file.readAsBytes();
        if (!mounted) return;
        ok = await deliverExport(context, dest, name, bytes, mime);
      }
      if (!mounted) return;
      if (!ok) {
        receipt = share
            ? 'Sharing cancelled.'
            : 'Save cancelled. No file was saved.';
      } else if (share) {
        receipt = 'Share sheet closed. Check the destination for your files.';
      } else {
        saved.add(name);
        receipt = verifiedBytes == null
            ? 'Saved $name in your chosen folder.'
            : 'Saved $name and verified $verifiedBytes bytes.';
        if (zip || pdf) {
          final kind = pdf ? "PDF" : "ZIP";
          final next = bundles.where((f) => !saved.contains(f)).firstOrNull;
          if (next != null) {
            selected = next;
            receipt = '$receipt Save the next $kind below.';
          } else if (bundles.length > 1) {
            receipt =
                'All ${bundles.length} ${kind}s saved in the folders you chose.';
          }
        }
      }
    } catch (_) {
      if (mounted)
        error = verify
            ? 'Could not verify the saved file. Keep this report open and try Downloads or use Share.'
            : 'Could not export this file. Try saving it to Files.';
    } finally {
      if (mounted) {
        setState(() => exporting = false);
      } else {
        await _clean(folder);
      }
    }
  }

  Widget menu(
    String value,
    List<String> names,
    ValueChanged<String> change,
    String label,
  ) => DropdownButtonFormField<String>(
    key: ValueKey('$label-$value'),
    initialValue: value,
    decoration: InputDecoration(labelText: label),
    isExpanded: true,
    items: [
      for (final n in names)
        DropdownMenuItem(
          value: n,
          child: Text(n, overflow: TextOverflow.ellipsis),
        ),
    ],
    onChanged: busy
        ? null
        : (v) {
            if (v != null) change(v);
          },
  );

  @override
  Widget build(BuildContext context) {
    final result = report;
    void step(int by) {
      if (busy || result == null) return;
      setState(() {
        page += by;
        if (result.pages.contains(selected)) selected = result.pages[page];
      });
    }

    final files = result == null
        ? <String>[]
        : [...pdfs, BrushReport.report, ...result.pages, ...result.bundles];
    return PopScope(
      canPop: !busy,
      child: AlertDialog(
        scrollable: true,
        insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        constraints: const BoxConstraints(maxWidth: 590),
        title: const Text('Compare brushes'),
        content: SizedBox(
          width: 510,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (testing) ...[
                Text(status, maxLines: 2, overflow: TextOverflow.ellipsis),
                LinearProgressIndicator(value: completed / tips.length),
                Text('$completed / ${tips.length}'),
              ] else if (result == null) ...[
                menu(
                  scope,
                  widget.scopes.keys.toList(),
                  (v) => setState(() {
                    scope = v;
                    error = null;
                  }),
                  'Test',
                ),
                const SizedBox(height: 12),
                if (tips.length > 200)
                  const Text(
                    'Choose a group of up to 200 tips to limit temporary storage.',
                  )
                else
                  Text('${tips.length} tips · Light and dark paper'),
                const Text(
                  'Run the brush test to create a PDF with stroke samples and CPU timings. Keep this window open.',
                ),
                const SizedBox(height: 8),
                const Text(
                  'Files include tip names, settings, sample strokes and device details. Nothing leaves the device until you share it.',
                ),
              ] else ...[
                Text(
                  '${result.rows.length} tips · ${pdfs.isEmpty
                      ? "Report ready"
                      : pdfs.length == 1
                      ? "PDF ready"
                      : "${pdfs.length} PDF parts ready"}',
                ),
                if (receipt != null)
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      receipt!,
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                  ),
                const SizedBox(height: 10),
                menu(
                  selected,
                  files,
                  (v) => setState(() {
                    selected = v;
                    receipt = null;
                    if (result.pages.contains(v))
                      page = result.pages.indexOf(v);
                  }),
                  'File to export',
                ),
                if (selected.endsWith('.pdf'))
                  Text(
                    '${pdfs.length > 1 ? "Send each PDF separately. " : ""}Share the report or save it and attach it in ChatGPT. It includes timings, settings and stroke samples. For images or text only, choose a JPEG sheet or TXT above.',
                  ),
                if (selected.endsWith('.zip'))
                  Text(
                    result.bundles.length > 1
                        ? 'Share all ZIPs together or save each part to Files. Attach all ${result.bundles.length} parts for every preview.'
                        : 'Save the ZIP to Files or share it directly. It includes brush samples, the report and timing data.',
                  ),
                const SizedBox(height: 10),
                if (result.pages.isNotEmpty) ...[
                  Image.file(
                    File('${result.folder.path}/${result.pages[page]}'),
                    height: 165,
                    fit: BoxFit.contain,
                    cacheWidth: 660,
                    semanticLabel:
                        'Light and dark brush samples, sheet ${page + 1}',
                  ),
                  if (result.pages.length > 1)
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        IconButton(
                          tooltip: 'Previous sheet',
                          onPressed: page == 0 ? null : () => step(-1),
                          icon: const Icon(Icons.chevron_left),
                        ),
                        Text('${page + 1} / ${result.pages.length}'),
                        IconButton(
                          tooltip: 'Next sheet',
                          onPressed: page + 1 == result.pages.length
                              ? null
                              : () => step(1),
                          icon: const Icon(Icons.chevron_right),
                        ),
                      ],
                    ),
                ],
                ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  title: const Text('Timing report'),
                  children: [
                    SelectableText(
                      result.summary,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ],
              if (error != null)
                Text(
                  error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
            ],
          ),
        ),
        actions: [
          if (testing)
            TextButton(
              onPressed: cancel
                  ? null
                  : () => setState(() {
                      cancel = true;
                      status = 'Stopping…';
                    }),
              child: const Text('Cancel'),
            )
          else ...[
            TextButton(
              onPressed: busy ? null : () => Navigator.pop(context),
              child: const Text('Close'),
            ),
            if (result == null)
              FilledButton(
                onPressed: tips.isEmpty || tips.length > 200 ? null : run,
                child: const Text('Run'),
              )
            else ...[
              TextButton(
                onPressed: busy ? null : () => send(ExportDestination.share),
                child: Text(
                  selected.endsWith('.pdf')
                      ? 'Share report'
                      : selected.endsWith('.zip')
                      ? result.bundles.length > 1
                            ? 'Share all ZIPs'
                            : 'Share ZIP'
                      : 'Share',
                ),
              ),
              FilledButton(
                onPressed: busy ? null : () => send(ExportDestination.files),
                child: Text(
                  selected.endsWith('.pdf')
                      ? 'Save PDF'
                      : selected.endsWith('.zip')
                      ? 'Save ZIP'
                      : 'Save file',
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }
}
