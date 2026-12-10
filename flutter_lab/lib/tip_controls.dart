import 'dart:math' as math;
import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';
import 'sketch.dart';

const _accent = Color(0xffed6a5a);
const _readout = Color(0xffffa193);
const _foreground = Color(0xfff0eeea);
const _panelColor = Color(0xff242327);
const _edge = Color(0xff4a474e);

/// The compact tablet panel contains two precision sliders. Phones display a
/// single readout that opens the same controls in a sheet.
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

  static Future<void> showSheet(
    BuildContext context, {
    required Sketch doc,
    bool colorPush = false,
    required VoidCallback onChanged,
    required VoidCallback onFinished,
  }) => showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: Colors.transparent,
    pageBuilder: (context, _, _) => SafeArea(
      child: Align(
        alignment: Alignment.centerRight,
        child: Padding(
          padding: const EdgeInsets.only(right: 4),
          child: Material(
            color: _panelColor,
            borderRadius: BorderRadius.circular(12),
            child: SizedBox(
              width: 56,
              height: math.min(380, MediaQuery.sizeOf(context).height * .9),
              child: StatefulBuilder(
                builder: (_, refresh) => _PrecisionControls(
                  doc: doc, colorPush: colorPush, vertical: true,
                  onChanged: () { onChanged(); refresh(() {}); },
                  onFinished: onFinished,
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    Widget readout() => Semantics(
      button: true,
      label: 'Adjust size and ${colorPush ? 'strength' : 'opacity'}',
      child: Tooltip(
        message: 'Adjust tip',
        excludeFromSemantics: true,
        child: TextButton(
          onPressed: () => showSheet(
            context,
            doc: doc,
            colorPush: colorPush,
            onChanged: onChanged,
            onFinished: onFinished,
          ),
          style: TextButton.styleFrom(
            foregroundColor: _foreground,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            minimumSize: const Size(46, 36),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(9),
            ),
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.tune, size: 16, color: _readout),
                const SizedBox(width: 5),
                Text(
                  '${doc.size.round()} ${_unit(context, doc)} · ${(doc.tipOpacity * 100).round()}%',
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 12,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (!vertical) return readout();
    return _TabletPanel(
      readout: readout(),
      controls: _PrecisionControls(
        doc: doc,
        colorPush: colorPush,
        vertical: true,
        onChanged: onChanged,
        onFinished: onFinished,
      ),
    );
  }
}

class _TabletPanel extends StatefulWidget {
  const _TabletPanel({required this.controls, required this.readout});
  final Widget controls, readout;
  @override
  State<_TabletPanel> createState() => _TabletPanelState();
}

class _TabletPanelState extends State<_TabletPanel> {
  bool collapsed = false;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, bounds) {
      final h = math.min(384.0, bounds.maxHeight),
          w = math.min(56.0, bounds.maxWidth);
      final compact =
          h < 160 || w < 44;
      Widget toggle() => IconButton(
        tooltip: collapsed ? 'Show tip sliders' : 'Hide tip sliders',
        constraints: BoxConstraints.tightFor(
          width: collapsed ? 40 : 32,
          height: collapsed ? 44 : 24,
        ),
        padding: EdgeInsets.zero,
        style: IconButton.styleFrom(
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        icon: Icon(
          collapsed ? Icons.tune : Icons.chevron_right,
          size: collapsed ? 20 : 18,
          color: _foreground,
        ),
        onPressed: () => setState(() => collapsed = !collapsed),
      );
      return Align(
        alignment: Alignment.centerRight,
        heightFactor: 1,
        widthFactor: 1,
        child: Material(
          color: _panelColor,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: const BorderSide(color: _edge),
          ),
          child: compact
              ? widget.readout
              : collapsed
              ? toggle()
              : SizedBox(
                  width: w,
                  height: h,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(4, 1, 4, 7),
                    child: Column(
                      children: [
                        Align(
                          alignment: Alignment.centerRight,
                          child: toggle(),
                        ),
                        Expanded(child: widget.controls),
                      ],
                    ),
                  ),
                ),
        ),
      );
    },
  );
}

String _screenUnit(BuildContext context) =>
    Theme.of(context).platform == TargetPlatform.iOS ? 'pt' : 'dp';
String _unit(BuildContext context, Sketch doc) =>
    doc.supportsScreenSize && doc.tips.useScreenSize
    ? _screenUnit(context)
    : 'px';

class _PrecisionControls extends StatelessWidget {
  const _PrecisionControls({
    required this.doc,
    required this.colorPush,
    required this.vertical,
    required this.onChanged,
    required this.onFinished,
  });
  final Sketch doc;
  final bool colorPush, vertical;
  final VoidCallback onChanged, onFinished;

  @override
  Widget build(BuildContext context) {
    final smudge = doc.tool == DrawingTool.smudge;
    final minSize = smudge ? 2.0 : 1.0;
    final diagonal = Offset(
      doc.width.toDouble(),
      doc.height.toDouble(),
    ).distance;
    final maxSize = math.max(
      doc.size,
      doc.activePixelTip != null
          ? 32.0
          : smudge
          ? 192.0
          : (2 * diagonal).clamp(4096.0, 65536.0),
    );
    final sizeRange = math.log(maxSize / minSize);
    double sizeAt(double t) => (minSize * math.exp(t * sizeRange))
        .roundToDouble()
        .clamp(minSize, maxSize);
    final unit = _unit(context, doc);
    final size = _PrecisionSlider(
      label: 'Size',
      value: '${doc.size.round()} $unit',
      vertical: vertical,
      position:
          math.log(doc.size.clamp(minSize, maxSize) / minSize) / sizeRange,
      format: (v) => '${sizeAt(v).round()} $unit',
      change: (v) {
        doc.changeTipSize(sizeAt(v));
        onChanged();
      },
      step: (d) {
        doc.changeTipSize((doc.size + d).clamp(minSize, maxSize));
        onChanged();
        onFinished();
      },
      onFinished: onFinished,
      chooseUnit: doc.supportsScreenSize
          ? (child) => PopupMenuButton<bool>(
              tooltip: 'Size units',
              initialValue: doc.tips.useScreenSize,
              onSelected: (screen) {
                doc.tips.useScreenSize = screen;
                onChanged();
                onFinished();
              },
              itemBuilder: (_) => [
                const PopupMenuItem(value: false, child: Text('Canvas pixels')),
                PopupMenuItem(
                  value: true,
                  child: Text('Screen size (${_screenUnit(context)})'),
                ),
              ],
              child: child,
            )
          : null,
    );
    final opacity = _PrecisionSlider(
      label: colorPush ? 'Strength' : 'Opacity',
      value: '${(doc.tipOpacity * 100).round()}%',
      vertical: vertical,
      position: ((doc.tipOpacity - .05) / .95).clamp(0, 1),
      format: (v) => '${(5 + 95 * v).round()} percent',
      change: (v) {
        doc.tipOpacity = (5 + 95 * v).round() / 100;
        onChanged();
      },
      step: (d) {
        doc.tipOpacity =
            ((doc.tipOpacity * 100).round() + d).clamp(5, 100) / 100;
        onChanged();
        onFinished();
      },
      onFinished: onFinished,
    );
    if (!vertical)
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [size, const SizedBox(height: 8), opacity],
      );
    return Column(
      children: [
        Expanded(child: size),
        Container(
          height: 1,
          margin: const EdgeInsets.symmetric(horizontal: 6),
          color: _edge,
        ),
        Expanded(child: opacity),
      ],
    );
  }
}

class _PrecisionSlider extends StatelessWidget {
  const _PrecisionSlider({
    required this.label,
    required this.value,
    required this.vertical,
    required this.position,
    required this.format,
    required this.change,
    required this.step,
    required this.onFinished,
    this.chooseUnit,
  });
  final String label, value;
  final bool vertical;
  final double position;
  final String Function(double) format;
  final ValueChanged<double> change;
  final ValueChanged<int> step;
  final VoidCallback onFinished;
  final Widget Function(Widget)? chooseUnit;

  @override
  Widget build(BuildContext context) {
    final caption = Text(
      label,
      maxLines: 1,
      style: TextStyle(
        color: _foreground,
        fontWeight: FontWeight.w600,
        fontSize: vertical ? 10 : 13,
      ),
    );
    Widget reading = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          value,
          style: TextStyle(
            fontSize: vertical ? 11 : 13,
            fontWeight: FontWeight.w600,
            fontFeatures: const [FontFeature.tabularFigures()],
            color: _readout,
          ),
        ),
        if (chooseUnit != null)
          Icon(
            Icons.arrow_drop_down,
            color: _readout,
            size: vertical ? 11 : 15,
          ),
      ],
    );
    if (chooseUnit != null) reading = chooseUnit!(reading);
    Widget stepButton(int delta) {
      final enabled = delta > 0 ? position < 1 : position > 0;
      return IconButton(
        tooltip:
            '${delta > 0 ? 'Increase' : 'Decrease'} ${label.toLowerCase()}',
        onPressed: enabled ? () => step(delta) : null,
        icon: Icon(delta > 0 ? Icons.add : Icons.remove, size: 16),
        style: IconButton.styleFrom(
          minimumSize: Size(vertical ? 28 : 40, vertical ? 28 : 40),
          fixedSize: Size(vertical ? 28 : 40, vertical ? 28 : 40),
          padding: EdgeInsets.zero,
          foregroundColor: _foreground,
          disabledForegroundColor: const Color(0xff817d82),
          backgroundColor: const Color(0xff39373c),
          disabledBackgroundColor: const Color(0xff302e32),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(7)),
        ),
      );
    }

    final slider = SliderTheme(
      data: SliderTheme.of(context).copyWith(
        trackHeight: 5,
        activeTrackColor: _accent,
        inactiveTrackColor: const Color(0xff55515c),
        thumbColor: _foreground,
        thumbShape: const _PrecisionThumb(),
        overlayColor: const Color(0x33ed6a5a),
        overlayShape: const RoundSliderOverlayShape(overlayRadius: 13),
        trackShape: const RoundedRectSliderTrackShape(),
      ),
      child: Semantics(
        label: label,
        child: Slider(
          key: ValueKey('tip-$label'),
          value: position.clamp(0, 1),
          semanticFormatterCallback: format,
          onChanged: change,
          onChangeEnd: (_) => onFinished(),
        ),
      ),
    );
    if (!vertical)
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [caption, reading],
          ),
          const SizedBox(height: 2),
          Row(
            children: [
              stepButton(-1),
              Expanded(child: slider),
              stepButton(1),
            ],
          ),
        ],
      );
    return Column(
      children: [
        SizedBox(height: 16, child: FittedBox(fit: BoxFit.scaleDown, child: caption)),
        SizedBox(height: 18, child: FittedBox(fit: BoxFit.scaleDown, child: reading)),
        Expanded(
          child: RotatedBox(
            quarterTurns: 3,
            child: Directionality(textDirection: TextDirection.ltr, child: slider),
          ),
        ),
        SizedBox(
          height: 24,
          child: FittedBox(child: Row(mainAxisSize: MainAxisSize.min, children: [
            stepButton(-1), stepButton(1),
          ])),
        ),
      ],
    );
  }
}

class _PrecisionThumb extends SliderComponentShape {
  const _PrecisionThumb();
  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) =>
      const Size.square(15);
  @override
  void paint(
    PaintingContext context,
    Offset center, {
    required Animation<double> activationAnimation,
    required Animation<double> enableAnimation,
    required bool isDiscrete,
    required TextPainter labelPainter,
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required TextDirection textDirection,
    required double value,
    required double textScaleFactor,
    required Size sizeWithOverflow,
  }) {
    context.canvas.drawCircle(center, 7.5, Paint()..color = _foreground);
    context.canvas.drawCircle(center, 2.5, Paint()..color = _accent);
  }
}
