import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'tip_icon.dart';

import 'package:image/image.dart' as img;

import 'gallery_store.dart';
import 'video_edit.dart';

enum GallerySort {
  manual('Manual order'),
  edited('Last edited'),
  created('Created'),
  opened('Last opened'),
  size('File size'),
  duration('Duration'),
  layers('Layers'),
  color('Dominant color'),
  resolution('Resolution'),
  ratio('Aspect ratio'),
  name('Name');

  const GallerySort(this.label);
  final String label;
  bool get startsHigh => ![manual, name, color].contains(this);
}

enum GalleryCategory {
  drawing('Drawings'),
  animation('Animations'),
  prototype('Prototypes'),
  comic('Comics'),
  image('Image imports'),
  video('Video imports'),
  gif('GIF imports'),
  hybrid('Hybrid'),
  stack('Stacks');

  const GalleryCategory(this.label);
  final String label;
}

typedef GalleryView = ({GallerySort sort, bool descending, bool grouped});
const manualView = (
  sort: GallerySort.manual,
  descending: false,
  grouped: false,
);
typedef _Info = ({GalleryCategory category, num value});
typedef _Input = ({
  String id,
  String path,
  String sketch,
  bool book,
  GalleryCategory? linked,
  int modified,
});

/// Weight saturated pixels so white paper and transparent space don't dominate.
/// The bin centered on red spans the seam at 360 degrees.
int dominantHue(img.Image image) {
  final votes = List.filled(24, 0.0);
  for (final p in image) {
    final range = p.maxChannelValue;
    if (p.a < range / 8) continue;
    final r = p.r / range, g = p.g / range, b = p.b / range;
    final top = math.max(r, math.max(g, b)),
        chroma = top - math.min(r, math.min(g, b));
    if (chroma < .08) continue;
    final hue = top == r
        ? (g - b) / chroma
        : top == g
        ? 2 + (b - r) / chroma
        : 4 + (r - g) / chroma;
    votes[(hue * 4).round() % 24] += chroma * p.a / range;
  }
  final max = votes.reduce(math.max);
  return max == 0 ? 24 : votes.indexOf(max);
}

// Executed off the input isolate and only for the chosen sort. Never load paint tiles.
Map<String, _Info> _inspect(({GalleryView view, List<_Input> files}) request) {
  final result = <String, _Info>{};
  final sort = request.view.sort;
  for (final p in request.files) {
    num value = 0;
    var category = p.linked ?? (p.book ? GalleryCategory.comic : GalleryCategory.drawing);
    try {
      if (p.linked == null && (request.view.grouped ||
          const {
            GallerySort.duration,
            GallerySort.layers,
            GallerySort.resolution,
            GallerySort.ratio,
          }.contains(sort))) {
        final data = jsonDecode(File(p.sketch).readAsStringSync()) as Map;
        final timeline = data['timeline'] as Map?;
        final frames = timeline?['frames'] as List? ?? [];
        final layers = data['layers'] as List;
        final raw = timeline?['videoEdit'];
        final edit = raw == null ? null : VideoEdit.fromJson(raw);
        if (!p.book) {
          if (edit != null) {
            final kinds = edit.assets.values.map((a) => a.kind);
            category = kinds.contains('video')
                ? GalleryCategory.video
                : kinds.contains('gif')
                ? GalleryCategory.gif
                : GalleryCategory.image;
          } else if (frames.length > 1) {
            category = GalleryCategory.animation;
          } else if (layers.any((l) => l['photoFile'] != null)) {
            category = GalleryCategory.image;
          }
        }
        if (sort == GallerySort.layers) value = layers.length;
        if (sort == GallerySort.resolution)
          value = data['width'] * data['height'];
        if (sort == GallerySort.ratio) {
          value = (data['galleryRotationQuarterTurns'] ?? 0).isOdd
              ? data['height'] / data['width']
              : data['width'] / data['height'];
        }
        if (sort == GallerySort.duration) {
          if (edit != null) {
            value = edit.durationUs;
          } else if (frames.length > 1) {
            final repeats = {
              for (final r in timeline?['repeats'] as List? ?? const [])
                r['first']: r,
            };
            var passes = 1;
            String? end;
            for (final f in frames) {
              if (repeats[f['id']] case final r?) {
                passes = r['passes'];
                end = r['last'];
              }
              value +=
                  passes *
                  ((f['durationUs'] ??
                          f['exposure'] * 1000000 / timeline!['fps'])
                      as num);
              if (f['id'] == end) passes = 1;
            }
          }
        }
      }
      switch (sort) {
        case GallerySort.created:
          final created = File('${p.path}/created').statSync();
          final name = File('${p.path}/name.txt').statSync();
          value = created.type == FileSystemEntityType.file
              ? created.modified.microsecondsSinceEpoch
              : math.min(p.modified, name.modified.microsecondsSinceEpoch);
        case GallerySort.opened:
          final opened = File('${p.path}/opened').statSync();
          if (opened.type == FileSystemEntityType.file)
            value = opened.modified.microsecondsSinceEpoch;
        case GallerySort.size:
          for (final f in Directory(
            p.path,
          ).listSync(recursive: true, followLinks: false)) {
            if (f is File) value += f.lengthSync();
          }
        case GallerySort.color:
          final png = File('${File(p.sketch).parent.path}/thumbnail.png');
          final image = png.existsSync()
              ? img.decodePng(png.readAsBytesSync())
              : null;
          value = image == null ? 24 : dominantHue(image);
        default:
          break;
      }
    } on Exception {
      // One old or unreadable drawing must not hide the rest of the gallery.
    }
    result[p.id] = (category: category, value: value);
  }
  return result;
}

abstract interface class CategorizedProject {
  GalleryCategory get category;
}

class GalleryIndex {
  Map<String, _Info> _info = {};
  final _keys = <String, (DateTime, String)>{};
  GalleryView? _view;
  Future<void> prepare(List<GalleryProject> projects, GalleryView view) async {
    if (!view.grouped &&
        const {
          GallerySort.name,
          GallerySort.edited,
          GallerySort.manual,
        }.contains(view.sort))
      return;
    if (_view?.sort != view.sort || _view?.grouped != view.grouped) {
      _keys.clear();
      _info = {};
    }
    final files = <_Input>[];
    for (final p in projects) {
      final linked = p is CategorizedProject ? (p as CategorizedProject).category : null;
      if (linked != null && view.sort != GallerySort.size && view.sort != GallerySort.opened) {
        _info[p.id] = (category: linked, value: switch (view.sort) {
          GallerySort.created => p.modified.microsecondsSinceEpoch,
          GallerySort.ratio => p.aspectRatio,
          GallerySort.color => 24,
          _ => 0,
        });
        continue;
      }
      if (view.sort != GallerySort.opened &&
          view.sort != GallerySort.size &&
          _keys[p.id] == (p.modified, p.sketchFile.path))
        continue;
      files.add((
        id: p.id,
        path: p.directory.path,
        sketch: p.sketchFile.path,
        book: p.book != null,
        linked: linked,
        modified: p.modified.microsecondsSinceEpoch,
      ));
    }
    if (files.isNotEmpty) {
      _info.addAll(await compute(_inspect, (view: view, files: files)));
      for (final p in projects) {
        _keys[p.id] = (p.modified, p.sketchFile.path);
      }
    }
    _view = view;
  }

  DateTime createdAt(GalleryProject project) {
    assert(_view?.sort == GallerySort.created);
    final micros = _info[project.id]?.value.toInt() ?? 0;
    return micros > 0
        ? DateTime.fromMicrosecondsSinceEpoch(micros)
        : project.modified;
  }

  GalleryCategory category(String id) =>
      _info[id]?.category ?? GalleryCategory.stack;

  List<String> arrange(
    List<String> ids,
    GalleryView view,
    Map<String, GalleryProject> projects,
    Map<String, String> stacks,
    Map<String, String> membership,
  ) {
    if (view == manualView) return ids;
    final rank = {for (final (i, id) in ids.indexed) id: i};
    final keys = <String, num>{};
    for (final p in projects.values) {
      final v = view.sort == GallerySort.edited
          ? p.modified.microsecondsSinceEpoch
          : _info[p.id]?.value ?? 0;
      keys[p.id] = v;
      final parent = membership[p.id];
      if (parent != null) {
        final previous = keys[parent];
        keys[parent] = previous == null
            ? v
            : switch (view.sort) {
                GallerySort.created => math.min(previous, v),
                GallerySort.size => previous + v,
                _ => math.max(previous, v),
              };
      }
    }
    String name(String id) =>
        (projects[id]?.name ?? stacks[id] ?? '').toLowerCase();
    return ids..sort((a, b) {
      if (view.grouped) {
        final group = category(a).index.compareTo(category(b).index);
        if (group != 0) return group;
      }
      final order = switch (view.sort) {
        GallerySort.manual => rank[a]!.compareTo(rank[b]!),
        GallerySort.name => name(a).compareTo(name(b)),
        _ => (keys[a] ?? 0).compareTo(keys[b] ?? 0),
      };
      return order == 0
          ? rank[a]!.compareTo(rank[b]!)
          : view.descending
          ? -order
          : order;
    });
  }
}

/// Keep the artwork visible while previewing the order. The arrows stay fixed
/// at the end of the row while the choices scroll on a narrow phone.
class GallerySortBar extends StatefulWidget {
  const GallerySortBar({super.key, required this.view, required this.preview});
  final GalleryView view;
  final ValueChanged<GalleryView> preview;

  @override
  State<GallerySortBar> createState() => _GallerySortBarState();
}

class _GallerySortBarState extends State<GallerySortBar> {
  final active = GlobalKey();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final item = active.currentContext;
      if (item != null) Scrollable.ensureVisible(item, alignment: .5);
    });
  }

  @override
  Widget build(BuildContext context) {
    final (:sort, :descending, :grouped) = widget.view;
    return Row(
      children: [
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                for (final option in GallerySort.values)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      key: option == sort ? active : null,
                      label: Text(option.label),
                      selected: option == sort,
                      onSelected: (chosen) {
                        if (chosen)
                          widget.preview((
                            sort: option,
                            descending: option.startsHigh,
                            grouped: grouped,
                          ));
                      },
                    ),
                  ),
              ],
            ),
          ),
        ),
        IconButton(
          tooltip: switch (sort) {
            GallerySort.manual => 'Manual order',
            GallerySort.name => descending ? 'Z to A' : 'A to Z',
            GallerySort.edited ||
            GallerySort.created ||
            GallerySort.opened => descending ? 'Newest first' : 'Oldest first',
            GallerySort.color => descending ? 'Reverse hue order' : 'Red first',
            GallerySort.ratio => descending ? 'Widest first' : 'Tallest first',
            GallerySort.duration =>
              descending ? 'Longest first' : 'Shortest first',
            GallerySort.layers =>
              descending ? 'Most layers first' : 'Fewest layers first',
            _ => descending ? 'Largest first' : 'Smallest first',
          },
          iconSize: 18,
          icon: TipIcon(descending ? Icons.arrow_downward : Icons.arrow_upward),
          onPressed: sort == GallerySort.manual
              ? null
              : () => widget.preview((
                  sort: sort,
                  descending: !descending,
                  grouped: grouped,
                )),
        ),
      ],
    );
  }
}
