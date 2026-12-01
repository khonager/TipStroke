import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'sketch.dart';

class TipControls extends StatelessWidget {
  const TipControls({
    super.key,
    required this.doc,
    required this.vertical,
    this.colorPush = false,
    required this.onChanged,
    required this.onFinished,
  });
  final Sketch doc;
  final bool vertical, colorPush;
  final VoidCallback onChanged, onFinished;

  @override
  Widget build(BuildContext context) {
    final pointUnit = Theme.of(context).platform == TargetPlatform.iOS
        ? 'pt'
        : 'dp';
    String unit() =>
        doc.supportsScreenSize && doc.tips.useScreenSize ? pointUnit : 'px';
    Widget tracks(double? height, VoidCallback update) {
      final smudge = doc.tool == DrawingTool.smudge;
      final minSize = smudge ? 2.0 : 1.0;
      final diagonal = Offset(
        doc.width.toDouble(),
        doc.height.toDouble(),
      ).distance;
      final nativeLimit = doc.activePixelTip != null
          ? 32.0
          : smudge
          ? 192.0
          : (2 * diagonal).clamp(4096.0, 65536.0);
      final maxSize = math.max(doc.size, nativeLimit);
      final sizeRange = math.log(maxSize / minSize);
      double sizeAt(double t) => (minSize * math.exp(t * sizeRange))
          .roundToDouble()
          .clamp(minSize, maxSize);
      final sizePosition =
          math.log(doc.size.clamp(minSize, maxSize) / minSize) / sizeRange;
      Widget control(
        String name,
        String value,
        double position,
        ValueChanged<double> change,
        String Function(double) format,
        ValueChanged<int> step,
      ) {
        Widget stepButton(int delta) => IconButton(
          tooltip:
              '${delta > 0 ? 'Increase' : 'Decrease'} ${name.toLowerCase()}',
          icon: Icon(delta > 0 ? Icons.add : Icons.remove, size: 18),
          onPressed: delta > 0 && position >= 1 || delta < 0 && position <= 0
              ? null
              : () {
                  step(delta);
                  update();
                  onFinished();
                },
        );
        final slider = Semantics(
          label: name,
          child: Slider(
            key: ValueKey('tip-$name'),
            value: position.clamp(0, 1),
            semanticFormatterCallback: format,
            onChanged: (v) {
              change(v);
              update();
            },
            onChangeEnd: (_) => onFinished(),
          ),
        );
        final readout = name != 'Size' || !doc.supportsScreenSize
            ? Text(value)
            : PopupMenuButton<bool>(
                tooltip: 'Size units',
                initialValue: doc.tips.useScreenSize,
                onSelected: (screen) {
                  doc.tips.useScreenSize = screen;
                  update();
                  onFinished();
                },
                itemBuilder: (_) => [
                  const PopupMenuItem(
                    value: false,
                    child: Text('Canvas pixels'),
                  ),
                  PopupMenuItem(
                    value: true,
                    child: Text('Screen size ($pointUnit)'),
                  ),
                ],
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Text(value),
                ),
              );
        if (height == null) {
          return Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [Text(name), readout],
              ),
              Row(
                children: [
                  stepButton(-1),
                  Expanded(child: slider),
                  stepButton(1),
                ],
              ),
            ],
          );
        }
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(name),
            readout,
            stepButton(1),
            SizedBox(
              height: height,
              child: RotatedBox(
                quarterTurns: 3,
                child: Directionality(
                  textDirection: TextDirection.ltr,
                  child: slider,
                ),
              ),
            ),
            stepButton(-1),
          ],
        );
      }

      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          control(
            'Size',
            '${doc.size.round()} ${unit()}',
            sizePosition,
            (v) => doc.changeTipSize(sizeAt(v)),
            (t) => '${sizeAt(t).round()} ${unit()}',
            (delta) =>
                doc.changeTipSize((doc.size + delta).clamp(minSize, maxSize)),
          ),
          if (height != null) const SizedBox(height: 8),
          control(
            colorPush ? 'Strength' : 'Opacity',
            '${(doc.tipOpacity * 100).round()}%',
            (doc.tipOpacity - .05) / .95,
            (v) => doc.tipOpacity = (5 + 95 * v).round() / 100,
            (v) => '${(5 + 95 * v).round()} percent',
            (delta) => doc.tipOpacity =
                ((doc.tipOpacity * 100).round() + delta).clamp(5, 100) / 100,
          ),
        ],
      );
    }

    if (vertical) {
      return LayoutBuilder(
        builder: (context, bounds) {
          final height = ((bounds.maxHeight - 316) / 2).clamp(48.0, 205.0);
          return Align(
            alignment: Alignment.centerRight,
            child: Padding(
              padding: const EdgeInsets.only(right: 8),
              child: SizedBox(
                width: 76,
                child: Material(
                  color: const Color(0xe6202125),
                  borderRadius: BorderRadius.circular(18),
                  child: SingleChildScrollView(
                    child: Padding(
                      padding: const EdgeInsets.all(8),
                      child: tracks(height, onChanged),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      );
    }
    return TextButton(
      onPressed: () => showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (context) => SafeArea(
          top: false,
          child: SingleChildScrollView(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
              child: StatefulBuilder(
                builder: (context, refresh) => tracks(null, () {
                  onChanged();
                  refresh(() {});
                }),
              ),
            ),
          ),
        ),
      ),
      child: Semantics(
        label: 'Adjust size and opacity',
        child: Text(
          '${doc.size.round()} ${unit()} · ${(doc.tipOpacity * 100).round()}%',
          textAlign: TextAlign.center,
        ),
      ),
    );
  }
}
