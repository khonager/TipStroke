import 'package:flutter/material.dart';
import 'brush_aids.dart';

Future<void> showBrushAids(BuildContext context, BrushAids aids) =>
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => StatefulBuilder(
        builder: (context, update) {
          Widget place(String label, AidPoint point) => TextButton(
            onPressed: () {
              aids.placing = point;
              Navigator.pop(context);
            },
            child: Text(label),
          );
          return SafeArea(
            top: false,
            child: SingleChildScrollView(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Brush aids',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    SwitchListTile(
                      title: const Text('Paint inside'),
                      subtitle: const Text(
                        'Keep paint inside the active layer’s existing marks.',
                      ),
                      value: aids.paintInside,
                      onChanged: (v) => update(() => aids.paintInside = v),
                    ),
                    SwitchListTile(
                      title: const Text('Elastic line'),
                      subtitle: const Text(
                        'Hold at the end of a stroke, then drag to bend it.',
                      ),
                      value: aids.elasticLine,
                      onChanged: (v) => update(() => aids.elasticLine = v),
                    ),
                    ListTile(
                      title: const Text('Mirror wheel'),
                      trailing: DropdownButton<int>(
                        value: aids.mirrorCopies,
                        onChanged: (v) => update(() {
                          aids.mirrorCopies = v!;
                          aids.placing = null;
                        }),
                        items: [
                          for (final i in [1, 2, 4, 6, 8, 12])
                            DropdownMenuItem(
                              value: i,
                              child: Text(i == 1 ? 'Off' : '$i copies'),
                            ),
                        ],
                      ),
                    ),
                    if (aids.mirrorCopies > 1)
                      place('Place mirror center', AidPoint.mirrorCenter),
                    ListTile(
                      title: const Text('Perspective ruler'),
                      trailing: DropdownButton<RulerMode>(
                        value: aids.ruler,
                        onChanged: (v) => update(() {
                          aids.ruler = v!;
                          aids.placing = null;
                        }),
                        items: const [
                          DropdownMenuItem(
                            value: RulerMode.off,
                            child: Text('Off'),
                          ),
                          DropdownMenuItem(
                            value: RulerMode.onePoint,
                            child: Text('One point'),
                          ),
                          DropdownMenuItem(
                            value: RulerMode.twoPoint,
                            child: Text('Two points'),
                          ),
                        ],
                      ),
                    ),
                    if (aids.hasRuler)
                      place(
                        'Place first vanishing point',
                        AidPoint.firstVanishing,
                      ),
                    if (aids.ruler == RulerMode.twoPoint)
                      place(
                        'Place second vanishing point',
                        AidPoint.secondVanishing,
                      ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
