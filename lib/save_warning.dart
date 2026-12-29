import 'app_accents.dart' show AppAccents;
import 'package:flutter/material.dart';

import 'editor_chrome.dart';
import 'tip_icon.dart';

class SaveWarning extends StatelessWidget {
  const SaveWarning({
    super.key,
    required this.lastSaved,
    required this.retry,
    required this.copy,
    required this.page,
    required this.busy,
  });
  final DateTime? lastSaved;
  final VoidCallback retry, copy;
  final bool page, busy;

  @override
  Widget build(BuildContext context) {
    final time = lastSaved;
    final stamp = time == null
        ? ''
        : 'Last saved ${DateUtils.isSameDay(time, DateTime.now()) ? '' : '${MaterialLocalizations.of(context).formatShortDate(time)} '}at ${TimeOfDay.fromDateTime(time).format(context)}. ';
    Widget action(String explanation, Widget button) => Padding(
      padding: const EdgeInsets.only(top: 6),
      child: LayoutBuilder(
        builder: (_, bounds) {
          if (bounds.maxWidth < 380 ||
              MediaQuery.textScalerOf(context).scale(14) > 18) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [Text(explanation), const SizedBox(height: 4), button],
            );
          }
          return Row(
            children: [
              Expanded(child: Text(explanation)),
              const SizedBox(width: 8),
              button,
            ],
          );
        },
      ),
    );
    return SafeArea(
      child: Align(
        alignment: Alignment.bottomCenter,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 540),
            child: ChromeIsland(
              child: ColoredBox(
                color: const Color(0xbb22242b),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Semantics(
                        liveRegion: true,
                        child: Row(
                          children: [
                            const TipIcon(
                              Icons.warning_amber_rounded,
                              color: AppAccents.saveWarning,
                              size: 30,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'Latest changes haven’t saved',
                                    style: TextStyle(
                                      fontSize: 18,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  Text('${stamp}Keep this drawing open.'),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      const Divider(),
                      action(
                        'Save to this drawing again',
                        OutlinedButton(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.white,
                          ),
                          onPressed: busy ? null : retry,
                          child: const Text('Retry'),
                        ),
                      ),
                      action(
                        page
                            ? 'Save this page alone as an editable file'
                            : 'Keep a separate editable file',
                        FilledButton(
                          onPressed: busy ? null : copy,
                          child: const Text('Save a copy'),
                        ),
                      ),
                      if (busy) const LinearProgressIndicator(),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
