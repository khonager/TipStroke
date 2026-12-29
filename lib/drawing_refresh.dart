import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'stylus_input.dart';

String _hz(double n) =>
    '${n.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '')} Hz';

Future<void> showDrawingRefresh(BuildContext context) async {
  try {
    final data = await StylusHost.channel.invokeMapMethod<String, dynamic>(
      'drawingRefresh',
    );
    if (!context.mounted) return;
    if (data == null) throw MissingPluginException();
    final observed = (data['observed'] as num).toDouble();
    final selected = (data['selected'] as num).toDouble();
    final rates = (data['rates'] as List).cast<num>();
    final choice = await showDialog<double>(
      context: context,
      builder: (dialog) => SimpleDialog(
        title: const Text('Drawing refresh rate'),
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
            child: Text(
              'Android reported ${_hz(observed)} when opened. '
              'Requests apply during touch or pen contact in the editor. '
              'Power and thermal limits may change the rate. Actual drawing FPS can be lower.',
            ),
          ),
          for (final entry in <double, String>{
            -1: 'Automatic (fastest during input)',
            0: 'System default',
            for (final hz in rates) hz.toDouble(): _hz(hz.toDouble()),
          }.entries)
            ListTile(
              title: Text(entry.value),
              selected: selected == entry.key,
              trailing: selected == entry.key ? const Icon(Icons.check) : null,
              onTap: () => Navigator.pop(dialog, entry.key),
            ),
        ],
      ),
    );
    if (choice != null) {
      await StylusHost.channel.invokeMethod<void>('drawingRefresh', choice);
    }
  } on MissingPluginException {
    if (context.mounted)
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Display settings are unavailable.')),
      );
  } on PlatformException {
    if (context.mounted)
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Reopen display settings to check available rates.'),
        ),
      );
  }
}
