import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> revealStudio(WidgetTester t, Finder target) async {
  final list = find.byKey(const PageStorageKey('studio-settings'));
  final scroll = find
      .descendant(of: list, matching: find.byType(Scrollable))
      .first;
  if (target.evaluate().isEmpty) {
    t.state<ScrollableState>(scroll).position.jumpTo(0);
    await t.pumpAndSettle();
    await t.scrollUntilVisible(target, 185, scrollable: scroll, maxScrolls: 70);
  }
  await t.ensureVisible(target);
  await t.pumpAndSettle();
}

Future<void> tapStudio(WidgetTester t, String key) async {
  final target = find.byKey(ValueKey(key));
  await revealStudio(t, target);
  await t.tap(target);
  await t.pumpAndSettle();
}
