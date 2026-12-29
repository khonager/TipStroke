import 'drawing_time.dart';
import 'package:flutter/material.dart';

import 'tip_icon.dart';
import 'brush_preferences.dart';
import 'gallery_inspection.dart';
import 'gallery_sort.dart';
import 'gallery_store.dart';
import 'gallery_facts.dart';
import 'sketch.dart' show DrawingTool;
import 'studio_activity.dart';

Future<void> showYearReview(
  BuildContext context,
  GalleryStore store,
  List<GalleryProject> projects,
) async {
  final index = GalleryIndex();
  await index.prepare(projects, (
    sort: GallerySort.created,
    descending: false,
    grouped: false,
  ));
  final prefs = await BrushPreferences.load(store.root);
  // Use the same live gallery scope as the mosaic, including work on
  // drawings created in previous years. Bound simultaneous file reads.
  final times = <GalleryProject,Map<int,int>>{};
  for (var i=0; i<projects.length; i+=12) {
    if (!context.mounted) return;
    await Future.wait(projects.skip(i).take(12).map((p) async {
      times[p] = await DrawingTime.read(p.directory);
    }));
  }
  if (!context.mounted) return;
  await Navigator.push(
    context,
    MaterialPageRoute<void>(
      builder: (_) => YearReview(
        projects: {
          for (final project in projects) project: index.createdAt(project),
        },
        times: times,
        activity: prefs.activity,
        names: {
          for (final entry in {
            ...penNibLabels,
            DrawingTool.pencil: 'Sketch pencil',
          }.entries)
            tipKey(entry.key, false): entry.value,
          tipKey(DrawingTool.eraser, true): 'Round eraser',
          for (final b in prefs.brushes) tipKey(b, false): b.name,
          for (final b in prefs.brushes) tipKey(b, true): b.name,
        },
      ),
    ),
  );
}

class YearReview extends StatefulWidget {
  const YearReview({
    super.key,
    this.times = const {},
    required this.projects,
    required this.activity,
    required this.names,
  });
  final Map<GalleryProject, DateTime> projects;
  final Map<GalleryProject,Map<int,int>> times;
  final StudioActivity activity;
  final Map<String, String> names;
  @override
  State<YearReview> createState() => _YearReviewState();
}

class _YearReviewState extends State<YearReview> {
  final _inspector = GalleryInspector(metadata: true, storage: true);
  final now = DateTime.now();
  late final years = <int>{
    now.year,
    ...widget.projects.values.map((d) => d.year),
    ...widget.activity.years,
    for (final p in widget.projects.keys) ...?widget.times[p]?.keys,
  }.toList()..sort((a, b) => b.compareTo(a));
  late int year = now.month == 1 && years.contains(now.year - 1)
      ? now.year - 1
      : years.first;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final counts = widget.activity.totals(year);
    var totalMs = 0, longestMs = 0;
    GalleryProject? longest;
    for (final project in widget.projects.keys) {
      final ms = widget.times[project]?[year] ?? 0;
      totalMs += ms;
      if (ms > longestMs) {
        longest = project;
        longestMs = ms;
      }
    }
    final shares = counts.entries
        .where((e) => e.key.startsWith('app:'))
        .fold<int>(0, (n, e) => n + e.value);
    final art =
        widget.projects.keys
            .where((p) => widget.projects[p]!.year == year)
            .toList()
          ..sort((a, b) => widget.projects[a]!.compareTo(widget.projects[b]!));
    final months = <int, int>{};
    for (final p in art) {
      final month = widget.projects[p]!.month;
      months[month] = (months[month] ?? 0) + 1;
    }
    final peak = months.keys.fold<int>(
      0,
      (a, b) => (months[a] ?? 0) >= months[b]! ? a : b,
    );
    final strokes = counts.entries
        .where((e) => e.key.startsWith('draw:') || e.key.startsWith('erase:'))
        .fold<int>(0, (n, e) => n + e.value);
    Widget headline(String number, String text, String caption) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            number,
            style: theme.textTheme.displayLarge?.copyWith(
              color: theme.colorScheme.primary,
              fontWeight: FontWeight.w800,
            ),
          ),
          Text(text, style: theme.textTheme.headlineSmall),
          const SizedBox(height: 8),
          Text(caption, style: theme.textTheme.bodyMedium),
        ],
      ),
    );
    Widget ranking(String title, String prefix) {
      final entries =
          counts.entries.where((e) => e.key.startsWith(prefix)).toList()
            ..sort((a, b) => b.value.compareTo(a.value));
      if (entries.isEmpty) return const SizedBox.shrink();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: theme.textTheme.titleLarge),
          for (final e in entries.take(10))
            Padding(
              padding: const EdgeInsets.only(top: 14),
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          widget.names[e.key] ??
                              (prefix == 'draw:' || prefix == 'erase:'
                                  ? 'Unavailable tip'
                                  : e.key.substring(prefix.length)),
                        ),
                      ),
                      Text('${e.value}', style: theme.textTheme.titleMedium),
                    ],
                  ),
                  const SizedBox(height: 5),
                  TweenAnimationBuilder<double>(
                    key: ValueKey((year, e.key)),
                    duration: const Duration(milliseconds: 500),
                    curve: Curves.easeOutCubic,
                    tween: Tween(begin: 0, end: e.value / entries.first.value),
                    builder: (_, v, _) => LinearProgressIndicator(
                      value: v,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 28),
        ],
      );
    }

    const inset = EdgeInsets.fromLTRB(20, 0, 20, 36);
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Year in review'),
          actions: [
            PopupMenuButton<int>(
              tooltip: 'Choose year',
              initialValue: year,
              onSelected: (v) => setState(() => year = v),
              itemBuilder: (_) => [
                for (final y in years)
                  PopupMenuItem(value: y, child: Text('$y')),
              ],
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    Text('$year', style: theme.textTheme.titleMedium),
                    const TipIcon(Icons.expand_more),
                  ],
                ),
              ),
            ),
          ],
          bottom: const TabBar(
            tabs: [
              Tab(text: 'Artwork'),
              Tab(text: 'Tools'),
              Tab(text: 'Sharing'),
            ],
          ),
        ),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 840),
              child: TabBarView(
                key: ValueKey(year),
                children: [
                  CustomScrollView(
                    slivers: [
                      SliverPadding(
                        padding: inset,
                        sliver: SliverMainAxisGroup(
                          slivers: [
                            SliverToBoxAdapter(
                              child: headline(
                                '${art.length}',
                                art.length == 1
                                    ? 'project created in $year'
                                    : 'projects created in $year',
                                peak == 0
                                    ? 'New gallery projects will appear here.'
                                    : 'Your busiest month was ${MaterialLocalizations.of(context).formatMonthYear(DateTime(year, peak))} with ${months[peak]} ${months[peak] == 1 ? "project" : "projects"}.',
                              ),
                            ),
                            if (longest != null)
                              SliverToBoxAdapter(
                                child: headline(
                                  activeDuration(totalMs),
                                  'active drawing time in $year',
                                  'Most time spent · ${longest.name} · ${activeDuration(longestMs)}',
                                ),
                              ),
                            if (art.isNotEmpty)
                              SliverToBoxAdapter(
                                child: _YearFacts(
                                  key: ValueKey(year),
                                  inspector: _inspector,
                                  projects: art,
                                ),
                              ),
                            SliverGrid.builder(
                              gridDelegate:
                                  const SliverGridDelegateWithMaxCrossAxisExtent(
                                    maxCrossAxisExtent: 260,
                                    crossAxisSpacing: 10,
                                    mainAxisSpacing: 10,
                                  ),
                              itemCount: art.length,
                              itemBuilder: (_, i) {
                                final p = art[i];
                                return Tooltip(
                                  message: p.name,
                                  child: InkWell(
                                    onTap: () => showDialog<void>(
                                      context: context,
                                      builder: (_) => Dialog(
                                        child: Column(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Flexible(
                                              child: InteractiveViewer(
                                                child: artworkImage(
                                                  galleryThumbnail(p),
                                                ),
                                              ),
                                            ),
                                            ListTile(
                                              title: Text(p.name),
                                              subtitle: Text(
                                                MaterialLocalizations.of(
                                                  context,
                                                ).formatMediumDate(
                                                  widget.projects[p]!,
                                                ),
                                              ),
                                              trailing: CloseButton(),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                    child: artworkImage(
                                      galleryThumbnail(p, maxEdge: 480),
                                    ),
                                  ),
                                );
                              },
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  ListView(
                    padding: inset,
                    children: [
                      headline(
                        '$strokes',
                        strokes == 1 ? 'tip stroke' : 'tip strokes',
                        'Drawing and erasing combined. Tool counts include completed edits since tracking began on this device.',
                      ),
                      ranking('Tools', 'tool:'),
                      ranking('Drawing tips', 'draw:'),
                      ranking('Eraser tips', 'erase:'),
                    ],
                  ),
                  ListView(
                    padding: inset,
                    children: [
                      headline(
                        '$shares',
                        shares == 1
                            ? 'share destination chosen'
                            : 'share destinations chosen',
                        'Counts reflect choices reported by the share sheet. Delivery is private.',
                      ),
                      ranking('Apps and actions', 'app:'),
                      ranking('People and groups', 'person:'),
                      if (counts.keys.any((k) => k.startsWith('person:')))
                        TextButton(
                          onPressed: () async {
                            final ok = await showDialog<bool>(
                              context: context,
                              builder: (ctx) => AlertDialog(
                                title: Text(
                                  'Forget recipient names for $year?',
                                ),
                                content: const Text(
                                  'Your app totals will stay the same.',
                                ),
                                actions: [
                                  TextButton(
                                    onPressed: () => Navigator.pop(ctx),
                                    child: const Text('Cancel'),
                                  ),
                                  TextButton(
                                    onPressed: () => Navigator.pop(ctx, true),
                                    child: const Text('Forget'),
                                  ),
                                ],
                              ),
                            );
                            if (ok == true && mounted)
                              setState(
                                () => widget.activity.forgetRecipients(year),
                              );
                          },
                          child: const Text('Forget recipient names'),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A snapshot of the projects still in the gallery, grouped by creation year.
/// Do not attribute later edits or disk usage to the original year.
class _YearFacts extends StatefulWidget {
  const _YearFacts({
    super.key,
    required this.inspector,
    required this.projects,
  });
  final GalleryInspector inspector;
  final List<GalleryProject> projects;

  @override
  State<_YearFacts> createState() => _YearFactsState();
}

class _YearFactsState extends State<_YearFacts> {
  Future<List<GalleryFacts>>? _data;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: ExpansionTile(
      tilePadding: EdgeInsets.zero,
      childrenPadding: const EdgeInsets.only(bottom: 12),
      title: const Text('Project details'),
      subtitle: const Text('Current contents of these projects'),
      onExpansionChanged: (open) {
        if (open && _data == null) {
          final read = Future.wait(widget.projects.map(widget.inspector.read));
          setState(() {
            _data = read;
          });
        }
      },
      children: [
        FutureBuilder<List<GalleryFacts>>(
          future: _data,
          builder: (_, snapshot) {
            final facts = snapshot.data;
            if (facts == null) return const LinearProgressIndicator();
            final bytes = facts.fold<int>(
              0,
              (n, item) => n + (item.bytes ?? 0),
            );
            final empty = facts
                .where((item) => item.content == DrawingContent.empty)
                .length;
            final layers = facts.fold<int>(
              0,
              (n, item) => n + (item.layers ?? 0),
            );
            final missing = facts
                .where((item) => item.content == null || item.bytes == null)
                .length;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '${GalleryFacts.size(bytes)} on disk · $layers ${layers == 1 ? "layer" : "layers"}',
                ),
                Text('$empty empty ${empty == 1 ? "project" : "projects"}'),
                if (missing > 0) Text('Partial totals · $missing unavailable'),
              ],
            );
          },
        ),
      ],
    ),
  );
}
