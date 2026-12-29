import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'fine_slider.dart';
import 'color_tools.dart';
import 'sketch.dart';

class LastStrokePanel extends StatefulWidget {
  const LastStrokePanel({
    super.key,
    required this.edit,
    required this.colors,
    required this.repaint,
  });
  final LastStrokeEdit edit;
  final ArtistColors colors;
  final VoidCallback repaint;
  @override
  State<LastStrokePanel> createState() => _LastStrokePanelState();
}

class _LastStrokePanelState extends State<LastStrokePanel> {
  LastStrokeEdit get edit => widget.edit;
  Timer? _timer;
  bool failed = false, applying = false;
  int generation = 0;
  bool hidden = false;

  void restore() {
    _timer?.cancel();
    generation++;
    edit.restore();
    widget.repaint();
    setState(() {
      failed = false;
      hidden = false;
    });
  }

  Widget selector() => Row(
    children: [
      Expanded(
        child: DropdownButton<int>(
          isExpanded: true,
          value: edit.index,
          onChanged: edit.changed
              ? null
              : (i) {
                  if (i == null) return;
                  restore();
                  setState(() => edit.select(i));
                },
          items: [
            for (var i = edit.count - 1; i >= 0; i--)
              DropdownMenuItem(
                value: i,
                child: Row(
                  children: [
                    Container(
                      width: 14,
                      height: 14,
                      decoration: BoxDecoration(
                        color: Color(edit.strokeColor(i)),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: Theme.of(context).colorScheme.outline,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        edit.label(i),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
      IconButton(
        tooltip: hidden ? 'Show stroke' : 'Hide stroke to identify it',
        onPressed: edit.changed
            ? null
            : () async {
                if (hidden) {
                  restore();
                  return;
                }
                setState(() => hidden = true);
                final ticket = ++generation;
                final ok = await edit.preview(hide: true);
                if (!mounted || ticket != generation) return;
                if (ok) {
                  widget.repaint();
                } else {
                  restore();
                  setState(() => failed = true);
                }
              },
        icon: Icon(
          hidden ? Icons.visibility_off_outlined : Icons.visibility_outlined,
        ),
      ),
    ],
  );

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void update(void Function() change) {
    setState(() {
      change();
      failed = false;
      generation++;
    });
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 65), preview);
  }

  Future<void> preview({bool apply = false}) async {
    _timer?.cancel();
    final ticket = ++generation;
    if (apply) setState(() => applying = true);
    final ok = await edit.preview();
    if (!mounted || ticket != generation) return;
    if (ok) widget.repaint();
    if (ok && apply && ModalRoute.of(context)!.isCurrent) {
      Navigator.pop(context, true);
      return;
    }
    setState(() {
      failed = !ok;
      applying = false;
    });
  }

  Widget control(
    String name,
    String label,
    double value,
    double min,
    double max,
    ValueChanged<double> change,
  ) => Row(
    children: [
      SizedBox(width: 76, child: Text(name)),
      Expanded(
        child: FineSlider(
          min: min,
          max: max,
          value: value,
          semanticFormatterCallback: (_) => label,
          onChanged: (v) => update(() => change(v)),
          onChangeEnd: (_) => preview(),
        ),
      ),
      SizedBox(
        width: 70,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerRight,
          child: Text(label),
        ),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final width = edit.originalWidth;
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        child: AbsorbPointer(
          absorbing: applying,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 6, 14, 10),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        edit.count > 1 ? 'Edit strokes' : 'Edit last stroke',
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 16,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Stroke color',
                      onPressed: hidden
                          ? null
                          : () async {
                              final picked = await chooseArtistColor(
                                context,
                                edit.color,
                                widget.colors,
                              );
                              if (mounted && picked != null)
                                update(() => edit.color = picked);
                            },
                      icon: Container(
                        height: 26,
                        width: 26,
                        decoration: BoxDecoration(
                          color: Color(edit.color),
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: Theme.of(context).colorScheme.outline,
                          ),
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Reset stroke',
                      onPressed: edit.changed
                          ? () {
                              edit.reset();
                              restore();
                            }
                          : null,
                      icon: const Icon(Icons.restart_alt),
                    ),
                  ],
                ),
                if (edit.count > 1) selector(),
                if (hidden)
                  const Text('Stroke hidden for preview')
                else ...[
                  control(
                    'Width',
                    '${edit.width.toStringAsFixed(1)} px',
                    edit.width,
                    width * .1,
                    math.max(width, math.min(8192.0, width * 3)),
                    (v) => edit.width = v,
                  ),
                  control(
                    'Opacity',
                    '${(edit.opacity * 100).round()}%',
                    edit.opacity,
                    math.min(.01, edit.opacity),
                    1,
                    (v) => edit.opacity = v,
                  ),
                  if (edit.canRelight)
                    control(
                      'Light',
                      '${(edit.light * 180 / math.pi).round()}°',
                      edit.light,
                      -math.pi,
                      math.pi,
                      (v) => edit.light = v,
                    ),
                ],
                if (failed)
                  const Text(
                    'Preview unavailable. Try a smaller width or reset the stroke.',
                  ),
                OverflowBar(
                  spacing: 8,
                  alignment: MainAxisAlignment.end,
                  children: [
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Cancel'),
                    ),
                    FilledButton(
                      onPressed: edit.changed
                          ? () => preview(apply: true)
                          : null,
                      child: const Text('Apply'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
