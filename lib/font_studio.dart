import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/material.dart';

import 'display_rotation.dart';
import 'editor_chrome.dart';
import 'font_library.dart';
import 'handwriting_font.dart';
import 'icon_exchange.dart';
import 'sketch.dart';
import 'sketch_store.dart';
import 'tip_icon.dart';

typedef LetterEditor = Widget Function(File file, String character);

class FontDraft {
  FontDraft(this.folder, this.name);
  final Directory folder;
  final String name;
  final masks = <int, Uint8List>{};
  final extra = <int>{};
  File sketch(int code) => File('${folder.path}/$code/sketch');
  File get record => File('${folder.path}/font.json');
  Future<void> save() async {
    await folder.create(recursive: true);
    final tmp = File('${record.path}.tmp');
    await tmp.writeAsString(
      jsonEncode({
        'name': name,
        'extra': extra.toList(),
        'masks': {
          for (final e in masks.entries)
            e.key.toString(): base64Encode(e.value),
        },
      }),
      flush: true,
    );
    await tmp.rename(record.path);
  }

  static Future<List<FontDraft>> list(Directory root) async {
    final result = <FontDraft>[];
    if (!await root.exists()) return result;
    await for (final d in root.list(followLinks: false)) {
      if (d is! Directory) continue;
      final file = File('${d.path}/font.json');
      if (!await file.exists()) continue;
      try {
        final json = jsonDecode(await file.readAsString()) as Map;
        final draft = FontDraft(d, json['name'] as String);
        draft.extra.addAll((json['extra'] as List).cast<int>());
        for (final e in (json['masks'] as Map).entries) {
          draft.masks[int.parse(e.key)] = base64Decode(e.value);
        }
        result.add(draft);
      } on FormatException {
        continue;
      }
    }
    return result;
  }
}

class FontStudio extends StatefulWidget {
  const FontStudio({super.key, required this.library, required this.editor});
  final FontLibrary library;
  final LetterEditor editor;
  @override
  State<FontStudio> createState() => _FontStudioState();
}

class _FontStudioState extends State<FontStudio> {
  final drafts = <FontDraft>[];
  FontDraft? current;
  bool busy = true;
  String? message;
  ArtistFont? proof;
  final sample = TextEditingController();
  @override
  void initState() {
    super.initState();
    run(() async {
      drafts.addAll(await FontDraft.list(widget.library.drafts));
    });
  }

  @override
  void dispose() {
    sample.dispose();
    super.dispose();
  }

  Future<void> run(Future<void> Function() task) async {
    setState(() {
      busy = true;
      message = null;
    });
    try {
      await task();
    } on FormatException catch (e) {
      message = e.message;
    } catch (e) {
      message = 'Could not complete the font operation. Check your files and try again.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<String?> ask(String title, String label, int max) async {
    String input = '';
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(
          autofocus: true,
          maxLength: max,
          decoration: InputDecoration(labelText: label),
          onChanged: (s) => input = s,
          onSubmitted: (s) => Navigator.pop(ctx, s.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, input.trim()),
            child: const Text('Add'),
          ),
        ],
      ),
    );
  }

  Future<void> create() async {
    final name = await ask('Create font', 'Font name', 48);
    if (name == null || name.isEmpty) return;
    await run(() async {
      final draft = FontDraft(
        Directory(
          '${widget.library.drafts.path}/${DateTime.now().microsecondsSinceEpoch}',
        ),
        name,
      );
      await draft.save();
      drafts.add(draft);
      current = draft;
      proof = null;
    });
  }

  Future<void> draw(FontDraft draft, int code) async {
    final file = draft.sketch(code);
    if (!await file.exists() && !await File('${file.path}.previous').exists()) {
      await file.parent.create(recursive: true);
      await SketchStore(file).save(Sketch(width: iconSide, height: iconSide));
    }
    if (!mounted) return;
    await Navigator.of(context).push(
      DrawingRoute(
        builder: (_) => widget.editor(file, String.fromCharCode(code)),
      ),
    );
    final png = await compute(iconMask, file.path);
    if (png == null) {
      draft.masks.remove(code);
    } else {
      draft.masks[code] = png;
    }
    proof = null;
    await draft.save();
  }

  Future<ArtistFont> buildProof(FontDraft draft) async {
    if (proof != null) return proof!;
    if (!sample.text.runes.any(draft.masks.containsKey)) {
      sample.text = String.fromCharCodes(draft.masks.keys.take(20));
    }
    final bytes = await compute(buildHandwritingFont, (
      draft.name,
      draft.masks,
    ));
    return proof = await widget.library.preview('${draft.name}.ttf', bytes);
  }

  Future<void> export(FontDraft draft) async {
    final font = await buildProof(draft);
    final name = draft.name.replaceAll(RegExp(r'[^a-zA-Z0-9 _-]'), '_');
    final saved = await FilePicker.saveFile(
      fileName: '$name.ttf',
      bytes: font.bytes!,
      mimeType: 'font/ttf',
    );
    if (saved != null) message = 'Saved $name.ttf';
  }

  Widget grid(FontDraft draft) {
    final basic = [for (int cp = 33; cp <= 126; cp++) cp];
    final accents = [
      for (int cp = 161; cp <= 255; cp++)
        if (cp != 173) cp,
      0x1e9e,
      0x20ac,
      0x2013,
      0x2014,
      0x2026,
    ];
    final chars = {
      ...basic.where((c) => c >= 65 && c <= 90),
      ...basic.where((c) => c >= 97 && c <= 122),
      ...basic.where((c) => c >= 48 && c <= 57),
      ...basic,
      ...accents,
    };
    return CustomScrollView(
      key: PageStorageKey(draft.folder.path),
      slivers: [
        SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${draft.masks.length} drawn · Space is automatic',
                style: const TextStyle(color: canvasAccent),
              ),
              const SizedBox(height: 8),
              const Text(
                'Tap a character to draw or edit it. Use the coral line as the baseline.',
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  OutlinedButton.icon(
                    onPressed: () async {
                      final more = await ask(
                        'Add characters',
                        'Type or paste characters',
                        128,
                      );
                      if (more == null) return;
                      draft.extra.addAll(
                        more.runes.where(
                          (cp) =>
                              cp > 32 &&
                              !chars.contains(cp) &&
                              String.fromCharCode(cp).trim().isNotEmpty,
                        ),
                      );
                      await run(draft.save);
                    },
                    icon: const TipIcon(Icons.add),
                    label: const Text('Add characters'),
                  ),
                  TextButton.icon(
                    onPressed: draft.masks.isEmpty
                        ? null
                        : () => run(() async {
                            await buildProof(draft);
                          }),
                    icon: const TipIcon(Icons.visibility_outlined),
                    label: const Text('Preview'),
                  ),
                  TextButton.icon(
                    onPressed: draft.masks.isEmpty
                        ? null
                        : () => run(() => export(draft)),
                    icon: const TipIcon(Icons.save_alt),
                    label: const Text('Export TTF'),
                  ),
                ],
              ),
              if (proof != null)
                TextField(
                  controller: sample,
                  decoration: const InputDecoration(
                    labelText: 'Try your font',
                    floatingLabelBehavior: FloatingLabelBehavior.always,
                    labelStyle: TextStyle(fontFamily: 'Nunito', fontSize: 16),
                  ),
                  style: TextStyle(fontFamily: proof!.family, fontSize: 36),
                ),
              const SizedBox(height: 12),
            ],
          ),
        ),
        SliverGrid.builder(
          gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: 86,
            crossAxisSpacing: 7,
            mainAxisSpacing: 7,
            mainAxisExtent: 72,
          ),
          itemCount: draft.extra.length + chars.length,
          itemBuilder: (_, i) {
            final code = i < draft.extra.length
                ? draft.extra.elementAt(i)
                : chars.elementAt(i - draft.extra.length);
            final label = String.fromCharCode(code), mask = draft.masks[code];
            return Material(
              color: mask == null
                  ? const Color(0xff333439)
                  : const Color(0xff523b3b),
              borderRadius: BorderRadius.circular(10),
              child: InkWell(
                key: ValueKey('glyph-$code'),
                onTap: () => run(() => draw(draft, code)),
                child: Semantics(
                  label: mask == null ? 'Draw $label' : 'Edit $label',
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      if (mask == null)
                        Text(
                          label,
                          style: const TextStyle(
                            fontSize: 26,
                            color: Colors.white70,
                          ),
                        )
                      else ...[
                        Image.memory(mask, width: 52, height: 52),
                        Positioned(
                          left: 4,
                          top: 2,
                          child: Text(
                            label,
                            style: const TextStyle(
                              color: canvasAccent,
                              fontSize: 12,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final draft = current;
    return SafeArea(
      child: Dialog(
        backgroundColor: const Color(0xfa25262b),
        insetPadding: const EdgeInsets.all(14),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720, maxHeight: 780),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              children: [
                Row(
                  children: [
                    if (draft != null)
                      IconButton(
                        tooltip: 'My font drafts',
                        onPressed: busy
                            ? null
                            : () => setState(() {
                                current = null;
                                proof = null;
                                message = null;
                              }),
                        icon: const TipIcon(Icons.arrow_back),
                      ),
                    Expanded(
                      child: Text(
                        draft?.name ?? 'Font Studio',
                        style: Theme.of(context).textTheme.titleLarge,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    IconButton(
                      tooltip: 'Close Font Studio',
                      onPressed: busy ? null : () => Navigator.pop(context),
                      icon: const TipIcon(Icons.close),
                    ),
                  ],
                ),
                if (message != null)
                  Text(message!, maxLines: 2, overflow: TextOverflow.ellipsis),
                Expanded(
                  child: busy
                      ? const Center(child: CircularProgressIndicator())
                      : draft == null
                      ? ListView(
                          children: [
                            ListTile(
                              leading: const TipIcon(
                                Icons.add,
                                color: canvasAccent,
                              ),
                              title: const Text('Create font'),
                              onTap: create,
                            ),
                            for (final item in drafts)
                              ListTile(
                                leading: const TipIcon(Icons.text_fields),
                                title: Text(item.name),
                                subtitle: Text('${item.masks.length} drawn'),
                                trailing: const TipIcon(Icons.chevron_right),
                                onTap: () => setState(() {
                                  sample.clear();
                                  current = item;
                                }),
                              ),
                          ],
                        )
                      : grid(draft),
                ),
                if (draft != null && !busy)
                  FilledButton(
                    onPressed: draft.masks.isEmpty
                        ? null
                        : () => run(() async {
                            final font = await buildProof(draft);
                            await widget.library.save(font);
                            if (context.mounted) Navigator.pop(context, font);
                          }),
                    child: const Text('Save & use font'),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
