import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/brush_catalog.dart';
import 'package:ink_lab/brush_preferences.dart';
import 'package:ink_lab/color_tools.dart';
import 'package:ink_lab/tip_library_actions.dart';
import 'package:ink_lab/tip_group_picker.dart';

Widget libraryMenu({
  required BrushPreferences library,
  required LibraryBrush active,
  String? initialCategory,
  ValueChanged<LibraryBrush>? onTipSaved,
}) => StatefulBuilder(
  builder: (context, refresh) {
    final rows = library.groupRows();
    final current = initialCategory ?? rows.keys.firstOrNull ?? '';
    return ExpandedTipGroups(
      navigation: 0,
      infoAbove: false,
      rowTop: 0,
      compact: const Size(280, 172),
      viewport: const Size(600, 600),
      picker: TipGroupPicker(
        anchor: GlobalKey(),
        panel: GlobalKey(),
        strip: GlobalKey(),
        scroll: ScrollController(),
        vertical: true,
        turns: 0,
        name: current,
        tips: [active],
        active: active.id,
        page: 0,
        onPage: (_) {},
        onSelect: (_) {},
        revision: 0,
        groupData: TipGroupData(
          library: library,
          erasing: false,
          pixelSettings: (size: 1, opacity: 1),
          rows: rows,
          activeRow: current,
          visible: {for (final b in library.brushesIn(null)) b.id: b},
          names: false,
          pages: {},
          toggleNames: () {},
          select: (_, _) {},
          adjust: () {},
          rename: library.renameCategory,
          move: (_, _, _, _) {},
          toggle: () {},
          changed: () {
            refresh(() {});
            library.save();
          },
          manage: (organize) => TipLibraryMenu(
            organize: organize,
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
            changed: () => refresh(() {}),
          ),
        ),
      ),
    );
  },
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
