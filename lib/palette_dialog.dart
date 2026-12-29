import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import 'palette_import.dart';
import 'photo_import.dart';
import 'quick_crop.dart';
import 'tip_icon.dart';

Future<PaletteDraft?> choosePalette(
  BuildContext context, {
  required bool fromImage,
}) async {
  final PaletteDraft draft;
  try {
    if (fromImage) {
      final file = await choosePhoto(title: 'Palette from image');
      if (file == null || !context.mounted) return null;
      final photo = await ImportPhoto.open(await readPhoto(file));
      if (!context.mounted) return null;
      final area = await photo.select(context, 'Generate');
      if (area == null || !context.mounted) return null;
      draft = (
        name: paletteName(file.name),
        colors: await photoPalette(photo, area),
      );
    } else {
      // Custom extensions are often missing from mobile MIME registries.
      final file = await FilePicker.pickFile(dialogTitle: 'Import palette');
      if (file == null || !context.mounted) return null;
      final length = await file.length();
      if (length == null || length > paletteByteLimit)
        throw const FormatException(
          'Choose a palette with a known size up to 256 KiB.',
        );
      draft = parsePalette(file.name, await file.readAsBytes());
    }
  } catch (error) {
    if (context.mounted)
      await showDialog<void>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Could not import palette'),
          content: Text(
            error is FormatException
                ? error.message
                : 'Could not open this file. Try another one.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('OK'),
            ),
          ],
        ),
      );
    return null;
  }
  if (!context.mounted) return null;
  var name = draft.name;
  var count = fromImage && draft.colors.length > 8 ? 8 : draft.colors.length;
  final excluded = <int>{};
  return showDialog<PaletteDraft>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, change) {
        final colors = draft.colors
            .take(count)
            .where((v) => !excluded.contains(v))
            .toList();
        return AlertDialog(
          scrollable: true,
          title: const Text('Preview palette'),
          content: SizedBox(
            width: 360,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextFormField(
                  initialValue: name,
                  decoration: const InputDecoration(labelText: 'Palette name'),
                  onChanged: (v) => change(() => name = v.trim()),
                ),
                const SizedBox(height: 12),
                Text('${colors.length} selected · Tap to toggle'),
                if (fromImage && draft.colors.length > 1)
                  Slider(
                    min: 1,
                    max: draft.colors.length.toDouble(),
                    value: count.toDouble(),
                    divisions: draft.colors.length - 1,
                    label: count.toString(),
                    onChanged: (v) => change(() => count = v.round()),
                  ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 4,
                  runSpacing: 4,
                  children: [
                    for (final v in draft.colors.take(count))
                      IconButton(
                        tooltip:
                            'Toggle #${v.toRadixString(16).substring(2).toUpperCase()}',
                        isSelected: !excluded.contains(v),
                        style: IconButton.styleFrom(
                          backgroundColor: Color(v),
                          side: const BorderSide(color: Colors.white30),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        onPressed: () => change(() {
                          if (!excluded.remove(v)) excluded.add(v);
                        }),
                        icon: TipIcon(
                          excluded.contains(v) ? Icons.close : Icons.check,
                          color:
                              ThemeData.estimateBrightnessForColor(Color(v)) ==
                                  Brightness.dark
                              ? Colors.white
                              : Colors.black,
                          size: 16,
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: name.isEmpty || colors.isEmpty
                  ? null
                  : () => Navigator.pop(c, (name: name, colors: colors)),
              child: const Text('Save palette'),
            ),
          ],
        );
      },
    ),
  );
}
