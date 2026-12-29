import 'package:flutter/material.dart';

class FrameRateField extends StatelessWidget {
  const FrameRateField({
    super.key,
    required this.controller,
    this.max = 60,
    this.guide = false,
    this.onChanged,
  });
  final TextEditingController controller;
  final int max;
  final bool guide;
  final VoidCallback? onChanged;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      TextFormField(
        controller: controller,
        selectAllOnFocus: true,
        keyboardType: TextInputType.number,
        decoration: InputDecoration(
          labelText: 'Frames per second',
          hintText: '1–$max',
        ),
        validator: (value) {
          final n = int.tryParse(value ?? '', radix: 10);
          return n == null || n < 1 || n > max ? 'Enter 1–$max' : null;
        },
        onChanged: (_) => onChanged?.call(),
      ),
      ValueListenableBuilder(
        valueListenable: controller,
        builder: (_, value, _) => Wrap(
          spacing: 6,
          children: [
            for (final n in {
              if (guide) ...[4, 6],
              12,
              15,
              24,
              25,
              30,
              60,
              max,
            })
              if (n <= max)
                ChoiceChip(
                  label: Text('$n fps'),
                  showCheckmark: false,
                  selected: value.text == '$n',
                  onSelected: (_) {
                    controller.text = '$n';
                    onChanged?.call();
                  },
                ),
          ],
        ),
      ),
    ],
  );
}

enum RateField { guide, project, frames }

class GuideRateDialog extends StatefulWidget {
  const GuideRateDialog({
    super.key,
    required this.rate,
    required this.max,
    this.field = RateField.guide,
  });
  final RateField field;
  final int rate, max;
  @override
  State<GuideRateDialog> createState() => _GuideRateDialogState();
}

class _GuideRateDialogState extends State<GuideRateDialog> {
  final form = GlobalKey<FormState>();
  late final rate = TextEditingController(text: widget.rate.toString());
  @override
  void dispose() {
    rate.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: Text(switch (widget.field) {
      RateField.guide => 'Drawing rate',
      RateField.project => 'Project FPS',
      RateField.frames => 'Frames',
    }),
    content: Form(
      key: form,
      child: widget.field == RateField.frames
          ? TextFormField(
              controller: rate,
              selectAllOnFocus: true,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                labelText: 'Output frames',
                hintText: '2–${widget.max}',
              ),
              validator: (value) {
                final n = int.tryParse(value ?? '', radix: 10);
                return n == null || n < 2 || n > widget.max
                    ? 'Enter 2–${widget.max}'
                    : null;
              },
            )
          : FrameRateField(
              controller: rate,
              max: widget.max,
              guide: widget.field == RateField.guide,
            ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () {
          if (form.currentState!.validate())
            Navigator.pop(context, int.parse(rate.text, radix: 10));
        },
        child: const Text('Apply'),
      ),
    ],
  );
}
