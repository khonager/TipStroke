import 'package:flutter/material.dart';
import 'photo_layer.dart';
import 'brush_catalog.dart';
import 'photo_shape_editor.dart';
import 'sketch.dart';

Future<bool> editPhotoTransform(
  BuildContext context,
  Sketch sketch,
  int index,
) async {
  final photo = sketch.layerPhoto(index);
  if (photo == null) return false;
  final next = await showDialog<PhotoLayer>(
    context: context,
    builder: (_) => _PhotoDialog(
      photo,
      sketch.eraserBrush,
      sketch.tips.sizes['eraser'] ?? 34,
      sketch.tips.opacities['eraser'] ?? 1,
    ),
  );
  if (next == null) return false;
  return sketch.placePhoto(index, next);
}

class _PhotoDialog extends StatefulWidget {
  const _PhotoDialog(
    this.photo,
    this.eraser,
    this.eraserSize,
    this.eraserOpacity,
  );
  final LibraryBrush? eraser;
  final double eraserSize, eraserOpacity;
  final PhotoLayer photo;
  @override
  State<_PhotoDialog> createState() => _PhotoDialogState();
}

class _PhotoDialogState extends State<_PhotoDialog> {
  late var shape = widget.photo;
  late final values = [
    widget.photo.x,
    widget.photo.y,
    widget.photo.scale,
    widget.photo.angle,
  ].map((v) => TextEditingController(text: v.toString())).toList();
  String? error;
  @override
  void dispose() {
    for (final t in values) {
      t.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Transform image'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < values.length; i++)
            TextField(
              controller: values[i],
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
                signed: true,
              ),
              decoration: InputDecoration(
                labelText: [
                  'Center X (px)',
                  'Center Y (px)',
                  'Scale',
                  'Rotation (degrees)',
                ][i],
              ),
            ),
          TextButton(
            onPressed: () async {
              final result = await editPhotoShape(
                context,
                shape,
                eraser: widget.eraser,
                eraserSize: widget.eraserSize,
                eraserOpacity: widget.eraserOpacity,
              );
              if (result != null && mounted) setState(() => shape = result);
            },
            child: const Text('Edit crop, warp or mask'),
          ),
          if (error != null) Text(error!),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () {
          final v = values.map((t) => double.tryParse(t.text)).toList();
          if (v.any((n) => n == null || !n.isFinite) || v[2]! <= 0) {
            setState(() => error = 'Enter finite values and a positive scale.');
            return;
          }
          Navigator.pop(context, shape.positioned(v[0]!, v[1]!, v[2]!, v[3]!));
        },
        child: const Text('Apply'),
      ),
    ],
  );
}
