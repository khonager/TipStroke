import 'package:share_plus/share_plus.dart' show XFile;
import 'export_destination.dart';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive_io.dart';
import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/material.dart';
import 'tip_icon.dart';

import 'artwork_export.dart';
import 'gallery_layout.dart';
import 'gallery_store.dart';
import 'page_exchange.dart';
import 'motion_export.dart';
import 'native_package.dart';
import 'progress_recording.dart';
import 'sketch.dart';
import 'sketch_store.dart';

enum BatchFormat {
  editable(
    'Editable TipStroke project',
    'tipstroke',
    'application/octet-stream',
  ),
  pages('All pages · PNG sequence','zip','application/zip'),
  png('PNG', 'png', 'image/png'),
  jpeg('JPEG', 'jpg', 'image/jpeg'),
  webp('WebP', 'webp', 'image/webp'),
  gif('Animation · GIF', 'gif', 'image/gif'),
  sequence('Animation · PNG sequence', 'zip', 'application/zip'),
  mp4('Animation · MP4', 'mp4', 'video/mp4'),
  progressGif('Drawing progress · GIF', 'gif', 'image/gif'),
  progressSequence('Drawing progress · PNG sequence', 'zip', 'application/zip'),
  progressMp4('Drawing progress · MP4', 'mp4', 'video/mp4');

  const BatchFormat(this.label, this.ext, this.mime);
  final String label, ext, mime;
  bool get isSequence =>
      this == BatchFormat.pages || this == BatchFormat.sequence || this == BatchFormat.progressSequence;
}

String safeExportName(String value) {
  final s = value.replaceAll(RegExp(r'[/\\\x00-\x1f]'), '_').trim();
  return s.isEmpty || s == '.' || s == '..' ? 'Drawing' : s;
}

Future<T> _withGalleryClip<T>(
  GalleryProject project,
  ClipFormat format,
  bool process,
  VideoExportTiming timing,
  ProgressExportSpeed speed,
  Future<T> Function(ClipSource) encode,
) async {
  if (process) {
    final dir = Directory('${project.sketchFile.path}.progress');
    final recording = ProgressRecording(dir);
    await recording.openForReplay();
    try {
      if (recording.count == 0) {
        throw StateError(
          recording.originalIssue ??
              '“${project.name}” has no drawing progress recording.',
        );
      }
      return await encode(
        progressSource(
          recording,
          recording.width,
          recording.height,
          turns: await SketchStore(project.sketchFile).readOrientation(),
          speed: speed,
        ),
      );
    } finally {
      await recording.closePlayback();
    }
  }
  return SketchStore(project.sketchFile).withAnimationFrames((
    drawing,
    readFrame,
  ) {
    if (drawing.frameCount < 2 && drawing.videoEdit == null)
      throw StateError('“${project.name}” has no animation.');
    return withExportPhotoFrames(
      (frames) => encode(
        timelineSource(
          drawing,
          project: project.directory,
          timing: timing,
          format: format,
          readFrame: readFrame,
          photoFrames: frames,
        ),
      ),
    );
  });
}

Future<void> _writeEditableBooks(
  File output,
  List<GalleryProject> projects,
  List<ProjectPackageStack> stacks,
  void Function(int, String) progress,
) async {
  File? drawings;
  try {
    if (projects.any((p) => p.book == null)) {
      final indices = <int, int>{};
      final inputs = <ProjectPackageInput>[], covers = <int, Uint8List>{};
      for (final (i, project) in projects.indexed) {
        if (project.book != null) continue;
        indices[i] = inputs.length;
        progress(i, project.name);
        final doc = Sketch();
        if (!await SketchStore(project.sketchFile).open(doc)) {
          throw StateError('Missing drawing: ${project.name}');
        }
        await addEditableDrawing(
          inputs,
          covers,
          doc,
          project.name,
          project.directory,
        );
      }
      final groups = <ProjectPackageStack>[];
      for (final stack in stacks) {
        final members = [
          for (final i in stack.members)
            if (indices[i] case final j?) j,
        ];
        if (members.isNotEmpty)
          groups.add((name: stack.name, members: members));
      }
      drawings = File('${output.path}.drawings');
      await compute(
        (r) => writeNativePackages(
          r.file,
          r.inputs,
          stacks: r.groups,
          covers: r.covers,
        ),
        (file: drawings, inputs: inputs, groups: groups, covers: covers),
      );
    }
    await writePageArchive(output, [
      for (final p in projects)
        if (p.book != null) (directory: p.directory, title: p.name),
    ], drawings: drawings);
  } finally {
    if (drawings != null && await drawings.exists()) await drawings.delete();
  }
}

Future<({Uint8List bytes, String name, String mime})> encodeGallerySelection(
  List<GalleryProject> projects,
  BatchFormat format,
  int edge,
  void Function(int, String) progress, {
  List<ProjectPackageStack> stacks = const [],
  VideoExportTiming timing = VideoExportTiming.smooth,
  ProgressExportSpeed speed = ProgressExportSpeed.normal,
}) async {
  if (projects.isEmpty) throw StateError('Select a drawing to export.');
  final temp = await Directory.systemTemp.createTemp('tipstroke-batch-');
  final package = <ProjectPackageInput>[], covers = <int, Uint8List>{};
  ZipFileEncoder? zip;
  try {
    if(format==BatchFormat.editable && projects.any((p)=>p.book!=null)){
      final file=File('${temp.path}/books.tipstroke');
      await _writeEditableBooks(file,projects,stacks,progress);
      return (bytes:await file.readAsBytes(),name:projects.length==1?'${safeExportName(projects.first.name)}.tipstroke':'Drawings.tipstroke',mime:format.mime);
    }
    if (projects.length > 1 && format != BatchFormat.editable)
      zip = ZipFileEncoder()..create('${temp.path}/selected.zip');
    int total = 0;
    for (int i = 0; i < projects.length; i++) {
      final p = projects[i], doc = Sketch();
      progress(i, p.name);
      final still = const {
        BatchFormat.png,
        BatchFormat.jpeg,
        BatchFormat.webp,
      }.contains(format);
      final process =
          format == BatchFormat.progressSequence ||
          format == BatchFormat.progressGif ||
          format == BatchFormat.progressMp4;
      final store = SketchStore(p.sketchFile);
      if (still) {
        await store.readArtwork(doc);
        p.book?.resolveColors(doc);
      } else if (format == BatchFormat.editable) {
        await store.open(doc);
      }
      Uint8List data;
      if (format == BatchFormat.editable) {
        await addEditableDrawing(package, covers, doc, p.name, p.directory);
        continue;
      } else if(format==BatchFormat.pages){
        final book=p.book;
        if(book==null)throw StateError('Select a multi-page project.');
        final sequence=File('${temp.path}/pages-$i.zip');
        await writePageSequence(sequence,book,(page)=>progress(i,'${p.name} · page ${page+1}'));
        data=await sequence.readAsBytes();
      } else if (still) {
        final f = switch (format) {
          BatchFormat.png => ArtworkFormat.png,
          BatchFormat.jpeg => ArtworkFormat.jpeg,
          _ => ArtworkFormat.webp,
        };
        data = await encodeCurrentArtwork(
          doc,
          f,
          divisor: 1,
          includePaper: true,
        );
      } else {
        final f = switch (format) {
          BatchFormat.mp4 || BatchFormat.progressMp4 => ClipFormat.mp4,
          BatchFormat.sequence ||
          BatchFormat.progressSequence => ClipFormat.sequence,
          _ => ClipFormat.gif,
        };
        data = await _withGalleryClip(
          p,
          f,
          process,
          timing,
          speed,
          (source) => encodeClip(source, f, edge),
        );
      }
      final name = '${safeExportName(p.name)}.${format.ext}';
      if (zip == null) return (bytes: data, name: name, mime: format.mime);
      total += data.length;
      if (total > 512 * 1024 * 1024)
        throw StateError('This export exceeds 512 MiB. Select fewer drawings.');
      final file = File(
        '${temp.path}/${(i + 1).toString().padLeft(3, '0')}-$name',
      );
      await file.writeAsBytes(data);
      await zip.addFile(file);
      await file.delete();
    }
    if (package.isNotEmpty) {
      final bytes = await compute(
        (request) => encodeNativePackages(
          request.projects,
          stacks: request.stacks,
          covers: request.covers,
        ),
        (projects: package, stacks: stacks, covers: covers),
      );
      return (
        bytes: bytes,
        name:
            '${projects.length == 1 ? safeExportName(projects.single.name) : 'Drawings'}.tipstroke',
        mime: format.mime,
      );
    }
    await zip!.close();
    zip = null;
    return (
      bytes: await File('${temp.path}/selected.zip').readAsBytes(),
      name: 'Drawings.zip',
      mime: 'application/zip',
    );
  } finally {
    if (zip != null) await zip.close();
    await temp.delete(recursive: true);
  }
}

Future<void> exportGallerySelection(
  BuildContext context,
  List<GalleryProject> projects, {
  GalleryLayout? layout,
}) async {
  for (final project in projects) {
    if (!await Directory('${project.directory.path}/canvas-views-v1').exists()) continue;
    if (!context.mounted) return;
    final accepted = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Export original page only?'),
        content: const Text('For canvases with multiple views, the gallery exports only the original page. Other pages, reading order and links stay in TipStroke. Open another page to export its artwork.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Continue')),
        ],
      ),
    );
    if (accepted != true) return;
    break;
  }
  if (!context.mounted) return;
  final byId = {for (final project in projects) project.id: project};
  final ordered = <GalleryProject>[];
  final stacks = <ProjectPackageStack>[];
  if (layout == null) {
    ordered.addAll(projects);
  } else {
    for (final id in layout.visibleIds(projects, null)) {
      final name = layout.stacks[id];
      if (name == null) {
        ordered.add(byId[id]!);
        continue;
      }
      final members = layout.visibleIds(projects, id);
      if (members.isEmpty) continue;
      stacks.add((
        name: name,
        members: [for (var i = 0; i < members.length; i++) ordered.length + i],
      ));
      ordered.addAll(members.map((member) => byId[member]!));
    }
  }
  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _Batch(ordered, stacks),
  );
}

Future<bool> deliverSelectedMedia(
  BuildContext context,
  List<GalleryProject> projects,
  BatchFormat format,
  int edge,
  void Function(int, String) progress, {
  bool share = false,
  ExportDestination? destination,
  VideoExportTiming timing = VideoExportTiming.smooth,
  ProgressExportSpeed speed = ProgressExportSpeed.normal,
}) async {
  final dir = await Directory.systemTemp.createTemp(
    'tipstroke-gallery-export-',
  );
  try {
    final files = <Map<String, String>>[];
    var total = 0;
    for (final (index, project) in projects.indexed) {
      final name = '${safeExportName(project.name)}.${format.ext}';
      final prefix = projects.length == 1
          ? ''
          : '${(index + 1).toString().padLeft(3, '0')}-';
      final file = File('${dir.path}/$prefix$name');
      if (format == BatchFormat.pages) {
        await writePageSequence(file,project.book!, (page) => progress(index,'${project.name} · page ${page+1}'));
      } else if (format == BatchFormat.mp4 ||
          format == BatchFormat.progressMp4 ||
          format.isSequence) {
        progress(index, project.name);
        await _withGalleryClip(
          project,
          format.isSequence ? ClipFormat.sequence : ClipFormat.mp4,
          format == BatchFormat.progressMp4 ||
              format == BatchFormat.progressSequence,
          timing,
          speed,
          (source) => format.isSequence
              ? writeClipSequence(file, source, longEdge: edge)
              : writeClipMp4(file, source, longEdge: edge),
        );
      } else {
        final result = await encodeGallerySelection(
          [project],
          format,
          edge,
          (_, name) => progress(index, name),
          speed: speed,
          timing: timing,
        );
        await file.writeAsBytes(result.bytes);
      }
      total += await file.length();
      if (projects.length > 1 && total > 512 * 1024 * 1024)
        throw StateError('This export exceeds 512 MiB. Select fewer drawings.');
      files.add({'path': file.path, 'name': name, 'mime': format.mime});
    }

    if (!context.mounted) return false;
    final target =
        destination ??
        (share ? ExportDestination.share : ExportDestination.library);
    if (files.length == 1) {
      final item = files.single;
      return await deliverExportFile(
        context,
        target,
        File(item['path']!),
        item['name']!,
        format.mime,
      );
    }
    if (target == ExportDestination.share && !format.isSequence) {
      return await shareExportFiles(context, [
        for (final item in files) XFile(item['path']!, mimeType: item['mime']),
      ]);
    }
    Future<File> archiveFiles() async {
      final archive = File('${dir.path}/Drawings.zip');
      final zip = ZipFileEncoder()..create(archive.path);
      try {
        for (final item in files) {
          await zip.addFile(File(item['path']!), null, ZipFileEncoder.store);
        }
      } finally {
        await zip.close();
      }
      return archive;
    }

    if (target == ExportDestination.files ||
        target == ExportDestination.share) {
      final archive = await archiveFiles();
      if (!context.mounted) return false;
      return await deliverExportFile(
        context,
        target,
        archive,
        'Drawings.zip',
        'application/zip',
      );
    }
    return await deliverLibraryBatch(context, files, archiveFiles);
  } finally {
    await dir.delete(recursive: true);
  }
}

class _Batch extends StatefulWidget {
  const _Batch(this.projects, this.stacks);
  final List<GalleryProject> projects;
  final List<ProjectPackageStack> stacks;
  @override
  State<_Batch> createState() => _BatchState();
}

class _BatchState extends State<_Batch> {
  var format = BatchFormat.editable;
  var edge = 1024;
  var timing = VideoExportTiming.smooth;
  var speed = ProgressExportSpeed.normal;
  bool busy = false;
  String? error;
  int index = 0;
  String current = '';
  Future<void> save({bool share = false}) async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final destination = share
          ? ExportDestination.share
          : await chooseExportDestination(context, format.mime);
      if (destination == null || !mounted) return;
      void progress(int i, String name) {
        if (mounted)
          setState(() {
            index = i;
            current = name;
          });
      }

      bool saved;
      if (format == BatchFormat.editable && widget.projects.any((p) => p.book != null)) {
        final tmp = await Directory.systemTemp.createTemp('tipstroke-mixed-');
        try {
          final filename=widget.projects.length==1?'${safeExportName(widget.projects.single.name)}.tipstroke':'Drawings.tipstroke';
          final output=File('${tmp.path}/$filename');
          await _writeEditableBooks(output,widget.projects,widget.stacks,progress);
          if(!mounted)return;
          saved=await deliverExportFile(context,destination,output,filename,format.mime);
        } finally { await tmp.delete(recursive:true); }
      } else if (format == BatchFormat.editable) {
        final drawings = <ProjectPackageInput>[], covers = <int, Uint8List>{};
        for (final (i, project) in widget.projects.indexed) {
          progress(i, project.name);
          final doc = Sketch();
          await SketchStore(project.sketchFile).open(doc);
          await addEditableDrawing(
            drawings,
            covers,
            doc,
            project.name,
            project.directory,
          );
        }
        if (!mounted) return;
        saved = await deliverEditableProjects(
          context,
          destination,
          drawings.length == 1 ? drawings.single.name : 'Drawings',
          drawings,
          covers: covers,
          stacks: widget.stacks,
        );
      } else if (format == BatchFormat.mp4 ||
          format == BatchFormat.progressMp4 ||
          format.isSequence ||
          ((destination == ExportDestination.library ||
                  (share &&
                      (format.mime.startsWith('image/') ||
                          format.mime.startsWith('video/')))) &&
              widget.projects.length > 1)) {
        saved = await deliverSelectedMedia(
          context,
          widget.projects,
          format,
          edge,
          progress,
          destination: destination,
          speed: speed,
          timing: timing,
        );
      } else {
        final result = await encodeGallerySelection(
          widget.projects,
          format,
          edge,
          progress,
          stacks: widget.stacks,
          speed: speed,
          timing: timing,
        );
        if (!mounted) return;
        saved = await deliverExport(
          context,
          destination,
          result.name,
          result.bytes,
          result.mime,
        );
      }
      if (saved && mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) setState(() => error = 'Could not export selection. $e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: AlertDialog(
      scrollable: true,
      title: Text(
        'Export ${widget.projects.length == 1 ? 'drawing' : '${widget.projects.length} drawings'}',
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DropdownButton<BatchFormat>(
            isExpanded: true,
            value: format,
            items: [
              for (final f in BatchFormat.values.where((f) =>
                  (f != BatchFormat.pages || widget.projects.every((p)=>p.book!=null)) &&
                  (widget.projects.every((p)=>p.book==null) || [BatchFormat.pages,BatchFormat.editable,BatchFormat.png,BatchFormat.webp,BatchFormat.jpeg].contains(f))))
                DropdownMenuItem(value: f, child: Text(f.label)),
            ],
            onChanged: busy ? null : (v) => setState(() => format = v!),
          ),
          if (format == BatchFormat.editable) ...[
            const Text(editableNotice),
            if (widget.projects.any((p) => p.book != null))
              const Text('Books are exported separately from drawing stacks.'),
          ],
          if (format == BatchFormat.mp4 || format == BatchFormat.progressMp4)
            Text(
              format == BatchFormat.mp4
                  ? 'MP4 includes unmuted audio within each animation.'
                  : 'Silent MP4 · No audio is included.',
            ),
          if ([
            BatchFormat.gif,
            BatchFormat.mp4,
            BatchFormat.sequence,
          ].contains(format))
            VideoTimingPicker(
              value: timing,
              onChanged: busy ? null : (v) => setState(() => timing = v),
            ),
          if ([
            BatchFormat.progressGif,
            BatchFormat.progressMp4,
            BatchFormat.progressSequence,
          ].contains(format))
            ProgressSpeedPicker(
              value: speed,
              onChanged: busy ? null : (v) => setState(() => speed = v),
            ),
          if (format.index >= BatchFormat.gif.index)
            DropdownButton<int>(
              isExpanded: true,
              value: edge,
              items: [
                for (final n in [512, 1024, 2048, 0])
                  DropdownMenuItem(
                    value: n,
                    child: Text(n == 0 ? 'Document size' : 'Up to $n px'),
                  ),
              ],
              onChanged: busy ? null : (v) => setState(() => edge = v!),
            ),
          if (busy) ...[
            Text('${index + 1} / ${widget.projects.length} · $current'),
            const LinearProgressIndicator(),
          ],
          if (error != null) Text(error!),
        ],
      ),
      actions: [
        TextButton(
          onPressed: busy ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        TextButton.icon(
          onPressed: busy ? null : () => save(share: true),
          icon: const TipIcon(Icons.ios_share),
          label: const Text('Share'),
        ),
        FilledButton(onPressed: busy ? null : save, child: const Text('Save')),
      ],
    ),
  );
}
