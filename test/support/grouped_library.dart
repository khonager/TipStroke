import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/brush_catalog.dart';
import 'package:ink_lab/brush_preferences.dart';
import 'package:ink_lab/color_tools.dart';
import 'package:ink_lab/tip_library_actions.dart';

Widget libraryMenu({
  required BrushPreferences library,
  required LibraryBrush active,
  String? initialCategory,
  ValueChanged<LibraryBrush>? onTipSaved,
}) => TipLibraryMenu(
  library: library,
  tip: active,
  row: initialCategory ?? '',
  erasing: false,
  color: 0xff222222,
  artistColors: ArtistColors(),
  onInkSelected: null,
  onSaved: (tip) {
    onTipSaved?.call(tip);
    library.save();
  },
  changed: () {},
);

Future<void> libraryAction(WidgetTester t, String label) async {
  await t.tap(find.byTooltip('Manage library'));
  await t.pumpAndSettle();
  await t.ensureVisible(find.text(label));
  await t.pumpAndSettle();
  await t.tap(find.text(label));
  await t.pumpAndSettle();
}

Future<void> settleWrites(WidgetTester t, BrushPreferences prefs) async {
  var saved = false;
  prefs.drained.then((_) => saved = true);
  for (int i = 0; i < 250 && !saved; i++) {
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 4)),
    );
    await t.pump(const Duration(milliseconds: 25));
  }
  expect(saved, isTrue);
}
