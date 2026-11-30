import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'photo_layer.dart';
import 'sketch.dart';

Future<void> recordPhotoGesture(
  BuildContext context,
  Sketch doc,
  int end,
  RecordingTiming timing,
) async {
  await showDialog<void>(
    barrierDismissible: false,
    context: context,
    builder: (_) => _PhotoMotion(doc, end, timing),
  );
}

class _PhotoMotion extends StatefulWidget {
  const _PhotoMotion(this.doc, this.end, this.timing);
  final Sketch doc;
  final int end;
  final RecordingTiming timing;
  @override
  State<_PhotoMotion> createState() => _PhotoMotionState();
}

class _PhotoMotionState extends State<_PhotoMotion> {
  late final original = widget.doc.layerPhoto(widget.doc.activeLayer)!;
  late PhotoLayer current = original;
  late PhotoLayer initial;
  late Offset down;
  final clock = Stopwatch();
  final samples = <MotionSample>[];
  var working = false;
  String? error;
  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !working,
    child: AlertDialog(
      title: const Text('Record image motion'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Drag, pinch or turn the image to record its movement.'),
            LayoutBuilder(
              builder: (context, box) {
                final scale = math.min(
                  box.maxWidth / widget.doc.width,
                  220 / widget.doc.height,
                );
                final w = widget.doc.width * scale,
                    h = widget.doc.height * scale;
                final iw =
                        current.width *
                        current.scale *
                        current.stretchX.abs() *
                        scale,
                    ih =
                        current.height *
                        current.scale *
                        current.stretchY.abs() *
                        scale;
                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onScaleStart: working
                      ? null
                      : (e) {
                          initial = current;
                          down = e.localFocalPoint;
                          samples.clear();
                          clock
                            ..reset()
                            ..start();
                          samples.add((micros: 0, pose: current));
                        },
                  onScaleUpdate: working
                      ? null
                      : (e) {
                          final d = (e.localFocalPoint - down) / scale;
                          setState(
                            () => current = initial.positioned(
                              initial.x + d.dx,
                              initial.y + d.dy,
                              (initial.scale * e.scale).clamp(.001, 1000),
                              initial.angle + e.rotation * 180 / math.pi,
                            ),
                          );
                          samples.add((
                            micros: clock.elapsedMicroseconds,
                            pose: current,
                          ));
                        },
                  child: SizedBox(
                    width: w,
                    height: h,
                    child: ColoredBox(
                      color: Colors.white,
                      child: ClipRect(
                        child: Stack(
                          children: [
                            Positioned(
                              left: current.x * scale - iw / 2,
                              top: current.y * scale - ih / 2,
                              width: iw,
                              height: ih,
                              child: Transform.rotate(
                                angle: current.angle * math.pi / 180,
                                child: Image.memory(
                                  Uint8List.sublistView(
                                    original.original,
                                    0,
                                    original.encodedLength,
                                  ),
                                  fit: BoxFit.fill,
                                  gaplessPlayback: true,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
            if (working) const LinearProgressIndicator(),
            if (error != null) Text(error!),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: working ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: working || samples.length < 2
              ? null
              : () async {
                  setState(() => working = true);
                  try {
                    final ok = await widget.doc.recordImageMotion(
                      samples,
                      widget.doc.selectedFrame,
                      widget.end,
                      widget.timing,
                    );
                    if (!ok) throw StateError('Recording range changed.');
                    if (context.mounted) Navigator.pop(context);
                  } catch (e) {
                    if (mounted)
                      setState(() {
                        working = false;
                        error = 'Motion could not be recorded.';
                      });
                  }
                },
          child: const Text('Apply motion'),
        ),
      ],
    ),
  );
}
