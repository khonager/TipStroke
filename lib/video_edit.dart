import 'dart:math' as math;

const maxVideoUs = 86400000000;
final _safeId = RegExp(r'^[a-zA-Z0-9_-]{1,100}$');
final _safeFile = RegExp(r'^[a-zA-Z0-9_-]{1,110}\.[a-zA-Z0-9]{1,12}$');
void _check(bool value, String message) {
  if (!value) throw FormatException(message);
}

class VideoAsset {
  VideoAsset(
    this.id,
    this.name,
    this.kind,
    this.fileName,
    this.durationUs, {
    this.nativeMetadata,
  }) {
    _check(
      _safeId.hasMatch(id) &&
          _safeFile.hasMatch(fileName) &&
          ['video', 'gif', 'image', 'audio'].contains(kind) &&
          durationUs > 0 &&
          durationUs <= maxVideoUs,
      'Invalid video asset',
    );
  }
  final String id, name, kind, fileName;
  final Map<String, dynamic>? nativeMetadata;
  final int durationUs;
  // Older projects only carry the nominal frame rate.
  late final List<int>? gifBoundaries = () {
    final ends = nativeMetadata?['gifEndsUs'];
    if (kind != 'gif' || ends is! List || ends.length > 10000) return null;
    final times = [0];
    for (final end in ends) {
      if (end is! int || end <= times.last || end > durationUs) return null;
      times.add(end);
    }
    return times.last == durationUs ? List<int>.unmodifiable(times) : null;
  }();

  int? gifBoundary(int us, int steps) {
    final times = gifBoundaries;
    if (times == null) return null;
    var lo = 0, hi = times.length - 1;
    while (lo < hi) {
      final mid = (lo + hi) ~/ 2;
      if (times[mid] < us) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    if (lo > 0 && us - times[lo - 1] < times[lo] - us) lo--;
    return times[(lo + steps).clamp(0, times.length - 1)];
  }

  double? get frameRate {
    final value = nativeMetadata?['frameRate'];
    return value is num && value.isFinite && value > 0
        ? value.toDouble()
        : null;
  }

  Map<String, dynamic> get json => {
    'id': id,
    'name': name,
    'kind': kind,
    'fileName': fileName,
    if (nativeMetadata != null) 'nativeMetadata': nativeMetadata,
    'durationUs': durationUs,
  };
  factory VideoAsset.fromJson(Map<String, dynamic> j) => VideoAsset(
    j['id'],
    j['name'],
    j['kind'],
    j['fileName'],
    j['durationUs'],
    nativeMetadata: j['nativeMetadata'] as Map<String, dynamic>?,
  );
}

enum ClipEasing { linear, smooth, hold }

class ClipPose {
  const ClipPose({
    this.x = 0,
    this.y = 0,
    this.scale = 1,
    this.rotation = 0,
    this.opacity = 1,
  });
  final double x, y, scale, rotation, opacity;
  bool get valid =>
      x >= -4 &&
      x <= 4 &&
      y >= -4 &&
      y <= 4 &&
      scale >= .05 &&
      scale <= 20 &&
      rotation >= -3600 &&
      rotation <= 3600 &&
      opacity >= 0 &&
      opacity <= 1;
  ClipPose lerp(ClipPose to, double t) => ClipPose(
    x: x + (to.x - x) * t,
    y: y + (to.y - y) * t,
    scale: scale + (to.scale - scale) * t,
    rotation: rotation + (to.rotation - rotation) * t,
    opacity: opacity + (to.opacity - opacity) * t,
  );
}

class ClipKey {
  const ClipKey(this.timeUs, this.pose, [this.easing = ClipEasing.linear]);
  final int timeUs;
  final ClipPose pose;
  final ClipEasing easing;
  Map<String, dynamic> get json => {
    'timeUs': timeUs,
    'easing': easing.name.toUpperCase(),
    'x': pose.x,
    'y': pose.y,
    'scale': pose.scale,
    'rotation': pose.rotation,
    'opacity': pose.opacity,
  };
  factory ClipKey.fromJson(Map<String, dynamic> j) => ClipKey(
    j['timeUs'],
    ClipPose(
      x: (j['x'] as num).toDouble(),
      y: (j['y'] as num).toDouble(),
      scale: (j['scale'] as num).toDouble(),
      rotation: (j['rotation'] as num).toDouble(),
      opacity: (j['opacity'] as num).toDouble(),
    ),
    ClipEasing.values.byName((j['easing'] as String).toLowerCase()),
  );
}

// Source offsets are in playback microseconds, including for reversed clips.
class ClipMix {
  const ClipMix({
    this.speed = 1,
    this.reverse = false,
    this.volume = 1,
    this.muted = false,
    this.fadeIn = 0,
    this.fadeOut = 0,
  });
  final double speed, volume, fadeIn, fadeOut;
  final bool reverse, muted;
  bool get valid =>
      speed >= .5 &&
      speed <= 2 &&
      volume >= 0 &&
      volume <= 2 &&
      fadeIn >= 0 &&
      fadeOut >= 0 &&
      fadeIn <= 5 &&
      fadeOut <= 5;
  Map<String, dynamic> get json => {
    'speed': speed,
    'reverse': reverse,
    'volume': volume,
    'muted': muted,
    'fadeIn': fadeIn,
    'fadeOut': fadeOut,
  };
  factory ClipMix.read(Map j) => ClipMix(
    speed: (j['speed'] as num).toDouble(),
    reverse: j['reverse'],
    volume: (j['volume'] as num).toDouble(),
    muted: j['muted'],
    fadeIn: (j['fadeIn'] as num).toDouble(),
    fadeOut: (j['fadeOut'] as num).toDouble(),
  );
  ClipMix change({
    double? speed,
    bool? reverse,
    double? volume,
    bool? muted,
    double? fadeIn,
    double? fadeOut,
  }) => ClipMix(
    speed: speed ?? this.speed,
    reverse: reverse ?? this.reverse,
    volume: volume ?? this.volume,
    muted: muted ?? this.muted,
    fadeIn: fadeIn ?? this.fadeIn,
    fadeOut: fadeOut ?? this.fadeOut,
  );
}

class TimedClip {
  TimedClip(this.asset, this.clip, this.start, {this.overlay = false}) {
    _check(
      asset.id == clip.assetId &&
          start >= 0 &&
          end <= maxVideoUs &&
          (asset.kind == 'image' ||
              clip.sourceInUs + clip.durationUs <= clip.limit(asset)),
      'Invalid clip timing',
    );
  }
  final VideoAsset asset;
  final bool overlay;
  final VideoClip clip;
  final int start;
  int get end => start + clip.durationUs;
  Map<String, dynamic> get json => {
    'asset': asset.json,
    'clip': clip.json,
    'start': start,
  };
  factory TimedClip.read(Map j) => TimedClip(
    VideoAsset.fromJson(j['asset']),
    VideoClip.fromJson(j['clip']),
    j['start'],
  );
}

class VideoClip {
  final ClipMix mix;
  int limit(VideoAsset a) =>
      math.min(maxVideoUs, (a.durationUs / mix.speed).round());
  int sourceAt(VideoAsset a, int local) {
    final t = ((sourceInUs + local) * mix.speed).floor();
    return (mix.reverse ? a.durationUs - 1 - t : t).clamp(0, a.durationUs - 1);
  }

  VideoClip adjusted(VideoAsset a, ClipMix m) {
    final ratio = mix.speed / m.speed;
    final span = (a.durationUs / m.speed).round();
    final length = math.max(1, (durationUs * ratio).round());
    final offset = (sourceInUs * ratio).round().clamp(
      0,
      math.max(0, span - length),
    );
    final from =
        (m.reverse == mix.reverse
                ? offset
                : math.max(0, span - length - offset))
            .toInt();
    return VideoClip(
      id,
      assetId,
      name,
      from,
      length,
      mix: m,
      overlayHidden: overlayHidden,
      abovePaintLayer: abovePaintLayer,
      transitionUs: math.min(transitionUs, length ~/ 2),
      keys: keys,
    );
  }

  VideoClip(
    this.id,
    this.assetId,
    this.name,
    this.sourceInUs,
    this.durationUs, {
    this.mix = const ClipMix(),
    this.transitionUs = 0,
    this.overlayHidden = false,
    this.abovePaintLayer,
    List<ClipKey> keys = const [],
  }) : keys = List.unmodifiable(keys) {
    _check(
      _safeId.hasMatch(id) &&
          _safeId.hasMatch(assetId) &&
          (abovePaintLayer == null || abovePaintLayer!.isNotEmpty) &&
          mix.valid &&
          name.length <= 120 &&
          sourceInUs >= 0 &&
          durationUs > 0 &&
          sourceInUs + durationUs <= maxVideoUs,
      'Invalid clip',
    );
    _check(
      transitionUs >= 0 &&
          transitionUs <= durationUs ~/ 2 &&
          keys.length <= 1000,
      'Invalid transition or key count',
    );
    for (int i = 0; i < keys.length; i++)
      _check(
        keys[i].timeUs.abs() <= maxVideoUs &&
            keys[i].pose.valid &&
            (i == 0 || keys[i - 1].timeUs < keys[i].timeUs),
        'Invalid transform keyframe',
      );
  }
  final String id, assetId, name;
  final int sourceInUs, durationUs, transitionUs;
  final List<ClipKey> keys;
  final bool overlayHidden;
  final String? abovePaintLayer;
  Map<String, dynamic> get json => {
    'id': id,
    'assetId': assetId,
    'name': name,
    if (mix != const ClipMix()) 'mix': mix.json,
    'sourceInUs': sourceInUs,
    'durationUs': durationUs,
    'transitionUs': transitionUs,
    if (overlayHidden) 'overlayHidden': true,
    if (abovePaintLayer != null) 'abovePaintLayer': abovePaintLayer,
    'keyframes': [for (final k in keys) k.json],
  };
  factory VideoClip.fromJson(Map<String, dynamic> j) => VideoClip(
    j['id'],
    j['assetId'],
    j['name'],
    j['sourceInUs'],
    j['durationUs'],
    mix: j['mix'] == null ? const ClipMix() : ClipMix.read(j['mix']),
    transitionUs: j['transitionUs'] ?? 0,
    overlayHidden: j['overlayHidden'] ?? false,
    abovePaintLayer: j['abovePaintLayer'] as String?,
    keys: [for (final k in (j['keyframes'] ?? []) as List) ClipKey.fromJson(k)],
  );
  int firstKeyAtOrAfter(int us) {
    var low = 0, high = keys.length;
    while (low < high) {
      final mid = (low + high) ~/ 2;
      if (keys[mid].timeUs < us) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    return low;
  }

  ClipPose poseAt(int us) {
    if (keys.isEmpty) return const ClipPose();
    if (us <= keys.first.timeUs) return keys.first.pose;
    if (us >= keys.last.timeUs) return keys.last.pose;
    final next = firstKeyAtOrAfter(us + 1);
    final a = keys[next - 1],
        b = keys[next],
        t = ((us - a.timeUs) / (b.timeUs - a.timeUs)).clamp(0.0, 1.0);
    return a.pose.lerp(b.pose, switch (a.easing) {
      ClipEasing.linear => t,
      ClipEasing.hold => 0,
      ClipEasing.smooth => t * t * (3 - 2 * t),
    });
  }

  VideoClip placedAbove(String? layerId) => VideoClip(
    id,
    assetId,
    name,
    sourceInUs,
    durationUs,
    transitionUs: transitionUs,
    keys: keys,
    mix: mix,
    overlayHidden: overlayHidden,
    abovePaintLayer: layerId,
  );

  VideoClip toggleOverlayVisibility() => VideoClip(
    id,
    assetId,
    name,
    sourceInUs,
    durationUs,
    transitionUs: transitionUs,
    keys: keys,
    mix: mix,
    overlayHidden: !overlayHidden,
    abovePaintLayer: abovePaintLayer,
  );

  VideoClip withKey(ClipKey key) => VideoClip(
    id,
    assetId,
    name,
    sourceInUs,
    durationUs,
    mix: mix,
    overlayHidden: overlayHidden,
    abovePaintLayer: abovePaintLayer,
    transitionUs: transitionUs,
    keys: ([...keys.where((k) => k.timeUs != key.timeUs), key]
      ..sort((a, b) => a.timeUs.compareTo(b.timeUs))),
  );
  VideoClip withoutKey(int time) => VideoClip(
    id,
    assetId,
    name,
    sourceInUs,
    durationUs,
    mix: mix,
    overlayHidden: overlayHidden,
    abovePaintLayer: abovePaintLayer,
    transitionUs: transitionUs,
    keys: keys.where((k) => k.timeUs != time).toList(),
  );
  VideoClip transition(int us) => us == transitionUs
      ? this
      : VideoClip(
          id,
          assetId,
          name,
          sourceInUs,
          durationUs,
          mix: mix,
          overlayHidden: overlayHidden,
          abovePaintLayer: abovePaintLayer,
          transitionUs: us,
          keys: keys,
        );
  VideoClip trim(int start, int end, {String? newId}) {
    final shift = start - sourceInUs;
    return VideoClip(
      newId ?? id,
      assetId,
      name,
      start,
      end - start,
      mix: mix,
      overlayHidden: overlayHidden,
      abovePaintLayer: abovePaintLayer,
      transitionUs: shift == 0 ? math.min(transitionUs, (end - start) ~/ 2) : 0,
      keys: [for (final k in keys) ClipKey(k.timeUs - shift, k.pose, k.easing)],
    );
  }
}

class VideoEdit {
  VideoEdit(
    Map<String, VideoAsset> assets,
    List<VideoClip> clips, {
    Map<String, int> overlayStarts = const {},
    Map<String, int> gapsUs = const {},
    this.drawingEndUs = 0,
  }) : gapsUs = Map.unmodifiable(gapsUs),
       overlayStarts = Map.unmodifiable(overlayStarts),
       assets = Map.unmodifiable(assets),
       clips = List.unmodifiable(clips) {
    _check(
      clips.isNotEmpty &&
          clips.length <= 1000 &&
          clips.map((v) => v.id).toSet().length == clips.length,
      'Invalid video clip sequence',
    );
    _check(
      assets.length <= 1000 && assets.entries.every((e) => e.key == e.value.id),
      'Invalid media asset table',
    );
    _check(
      overlayStarts.length <= clips.length &&
          clips
              .take(sequenceLength)
              .every(
                (c) =>
                    !overlayStarts.containsKey(c.id) &&
                    c.abovePaintLayer == null,
              ) &&
          clips
              .skip(sequenceLength)
              .every(
                (c) => overlayStarts.containsKey(c.id) && c.transitionUs == 0,
              ) &&
          overlayStarts.values.every((t) => t >= 0 && t <= maxVideoUs),
      'Invalid overlay timing',
    );
    final sequenceIds = clips.take(sequenceLength).map((c) => c.id).toSet();
    _check(
      drawingEndUs >= 0 &&
          drawingEndUs <= maxVideoUs &&
          gapsUs.entries.every(
            (e) =>
                sequenceIds.contains(e.key) &&
                e.value >= 0 &&
                e.value <= maxVideoUs,
          ) &&
          clips.every((c) => c.transitionUs == 0 || (gapsUs[c.id] ?? 0) == 0),
      'Invalid drawing gap',
    );
    _check(
      clips.first.transitionUs == 0 &&
          durationUs <= maxVideoUs &&
          clips.fold(0, (n, c) => n + c.keys.length) <= 10000,
      'Invalid video duration or keyframes',
    );
    for (int i = 0; i < clips.length; i++) {
      final c = clips[i], a = assets[c.assetId];
      _check(
        a != null &&
            a.kind != 'audio' &&
            (a.kind == 'image' || c.sourceInUs + c.durationUs <= c.limit(a)),
        'Clip extends beyond the source',
      );
      _check(
        i == 0 || c.transitionUs <= clips[i - 1].durationUs ~/ 2,
        'Clip overlaps more than half of prior clip',
      );
    }
  }
  final Map<String, VideoAsset> assets;
  final List<VideoClip> clips;
  final Map<String, int> overlayStarts;
  // Empty time on the main track belongs to the clip that follows it.
  final Map<String, int> gapsUs;
  final int drawingEndUs;
  VideoEdit withDrawingEnd(int end) => end == drawingEndUs
      ? this
      : VideoEdit(
          assets,
          clips,
          overlayStarts: overlayStarts,
          gapsUs: gapsUs,
          drawingEndUs: end,
        );

  VideoEdit placeAt(int index, int timeUs) {
    final clip = clips[index];
    if (timeUs == startUs(index)) return this;
    if (isOverlay(index)) return moveOverlayTo(index, timeUs);
    if (clip.transitionUs > 0 && timeUs < startUs(index)) return this;
    final earliest = index == 0
        ? 0
        : startUs(index - 1) + clips[index - 1].durationUs;
    final gap = math.max(0, timeUs - earliest);
    if (gap == (gapsUs[clip.id] ?? 0) && clip.transitionUs == 0) return this;
    final gaps = Map.of(gapsUs)..remove(clip.id);
    if (gap > 0) gaps[clip.id] = gap;
    return VideoEdit(
      assets,
      List.of(clips)..[index] = clip.transition(0),
      gapsUs: gaps,
      overlayStarts: overlayStarts,
      drawingEndUs: drawingEndUs,
    );
  }

  late final bool hasPaintLayerPlacement = clips.any(
    (c) => c.abovePaintLayer != null,
  );
  int get sequenceLength => clips.length - overlayStarts.length;
  bool isOverlay(int i) => i >= sequenceLength;
  late final List<int> _starts = () {
    var end = 0;
    return [
      for (final c in clips)
        (() {
          final overlay = overlayStarts[c.id];
          if (overlay != null) return overlay;
          final start = end + (gapsUs[c.id] ?? 0) - c.transitionUs;
          end = start + c.durationUs;
          return start;
        })(),
    ];
  }();
  int startUs(int i) => _starts[i];
  late final int durationUs = math.max(
    drawingEndUs,
    List.generate(
      clips.length,
      (i) => startUs(i) + clips[i].durationUs,
    ).reduce(math.max),
  );
  int indexAt(int us) {
    int lo = 0, hi = sequenceLength;
    while (lo < hi) {
      final mid = (lo + hi) ~/ 2;
      if (startUs(mid) <= us) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    return math.max(0, lo - 1);
  }

  /// A held still or empty gap can reuse the composited preview across ticks.
  /// Moving sources and changing crossfades always request their next frame.
  bool sameStillFrame(int previousUs, int nextUs) {
    if (previousUs == nextUs) return true;
    final previous = samples(previousUs), next = samples(nextUs);
    if (previous.length != next.length) return false;
    for (var i = 0; i < next.length; i++) {
      final a = previous[i], b = next[i], clip = b.clip;
      if (!identical(a.clip, clip) ||
          a.opacity != b.opacity ||
          assets[clip.assetId]!.kind != 'image')
        return false;
      final p = clip.poseAt(a.localUs), q = clip.poseAt(b.localUs);
      if (p.x != q.x ||
          p.y != q.y ||
          p.rotation != q.rotation ||
          p.scale != q.scale ||
          p.opacity != q.opacity)
        return false;
    }
    return true;
  }

  /// Groups sampled media by the number of paint layers underneath it.
  /// A removed paint layer returns its overlays to the backing media track.
  Map<int, Set<String>> mediaByPaintDepth(int timeUs, List<String> paintIds) {
    final depths = {for (final (i, id) in paintIds.indexed) id: i + 1};
    final groups = <int, Set<String>>{};
    for (final sample in samples(timeUs)) {
      final depth = depths[sample.clip.abovePaintLayer] ?? 0;
      (groups[depth] ??= <String>{}).add(sample.clip.id);
    }
    return groups;
  }

  Map<String, dynamic> get json => {
    'assets': [for (final a in assets.values) a.json],
    'clips': [for (final c in clips) c.json],
    if (overlayStarts.isNotEmpty) 'overlayStarts': overlayStarts,
    if (gapsUs.isNotEmpty) 'gapsUs': gapsUs,
    if (drawingEndUs > 0) 'drawingEndUs': drawingEndUs,
  };
  factory VideoEdit.fromJson(Map<String, dynamic> data) {
    try {
      final assets = <String, VideoAsset>{};
      for (final j in data['assets'] as List) {
        final a = VideoAsset.fromJson(j);
        _check(!assets.containsKey(a.id), 'Duplicate asset ID');
        assets[a.id] = a;
      }
      return VideoEdit(
        assets,
        [for (final c in data['clips'] as List) VideoClip.fromJson(c)],
        overlayStarts: Map<String, int>.from(data['overlayStarts'] ?? const {}),
        gapsUs: Map<String, int>.from(data['gapsUs'] ?? const {}),
        drawingEndUs: data['drawingEndUs'] ?? 0,
      );
    } catch (e) {
      throw FormatException('Invalid video edit: $e');
    }
  }
  VideoEdit normalized(
    List<VideoClip> next, {
    Map<String, int>? starts,
    Map<String, VideoAsset>? remainingAssets,
  }) => VideoEdit(
    remainingAssets ?? assets,
    [
      for (int i = 0; i < next.length; i++)
        next[i].transition(
          i == 0 || (starts ?? overlayStarts).containsKey(next[i].id)
              ? 0
              : math.min(
                  next[i].transitionUs,
                  math.min(next[i].durationUs, next[i - 1].durationUs) ~/ 2,
                ),
        ),
    ],
    drawingEndUs: drawingEndUs,
    gapsUs: {
      for (final clip in next)
        if (clip.transitionUs == 0 && gapsUs.containsKey(clip.id))
          clip.id: gapsUs[clip.id]!,
    },
    overlayStarts: {
      for (final clip in next)
        if ((starts ?? overlayStarts)[clip.id] case final int t) clip.id: t,
    },
  );
  VideoEdit replace(int index, VideoClip clip, {int? overlayStartUs}) =>
      normalized(
        List.of(clips)..[index] = clip,
        starts: overlayStartUs == null
            ? overlayStarts
            : {...overlayStarts, clip.id: overlayStartUs},
      );
  VideoEdit split(int index, int localUs, String newId) {
    final c = clips[index], point = c.sourceInUs + localUs;
    _check(localUs > 0 && localUs < c.durationUs, 'Split inside a clip');
    return normalized(
      [
        ...clips.take(index),
        c.trim(c.sourceInUs, point),
        c.trim(point, c.sourceInUs + c.durationUs, newId: newId),
        ...clips.skip(index + 1),
      ],
      starts: {
        ...overlayStarts,
        if (isOverlay(index)) newId: startUs(index) + localUs,
      },
    );
  }

  VideoEdit duplicate(int index, String newId) {
    final original = clips[index];
    final copy = VideoClip(
      newId,
      original.assetId,
      original.name,
      original.sourceInUs,
      original.durationUs,
      mix: original.mix,
      keys: original.keys,
      overlayHidden: original.overlayHidden,
      abovePaintLayer: original.abovePaintLayer,
    );
    return normalized(
      List.of(clips)..insert(index + 1, copy),
      starts: {...overlayStarts, if (isOverlay(index)) newId: startUs(index)},
    );
  }

  VideoEdit moveOverlayTo(int index, int timeUs) {
    _check(isOverlay(index), 'Select an overlay');
    return VideoEdit(
      assets,
      clips,
      gapsUs: gapsUs,
      drawingEndUs: drawingEndUs,
      overlayStarts: {...overlayStarts, clips[index].id: timeUs},
    );
  }

  VideoEdit move(int from, int to) {
    _check(isOverlay(from) == isOverlay(to), 'Reorder within the same track');
    final copy = List.of(clips), c = copy.removeAt(from);
    copy.insert(to, c);
    return normalized(copy);
  }

  VideoEdit? remove(int index) {
    final remaining = List.of(clips);
    final removed = remaining.removeAt(index);
    if (remaining.isEmpty) return null;
    final stillUsed = remaining.any((clip) => clip.assetId == removed.assetId);
    return normalized(
      remaining,
      remainingAssets: stillUsed
          ? assets
          : (Map.of(assets)..remove(removed.assetId)),
    );
  }

  List<({VideoClip clip, int localUs, double opacity})> samples(int timeUs) {
    final time = timeUs.clamp(0, durationUs - 1), index = indexAt(time);
    final local = time - startUs(index);
    final c = clips[index];
    return [
      if (sequenceLength > 0 && local >= 0 && local < c.durationUs) ...[
        if (index > 0 && local < c.transitionUs)
          (
            clip: clips[index - 1],
            localUs: time - startUs(index - 1),
            opacity: 1 - local / c.transitionUs,
          ),
        (
          clip: c,
          localUs: local,
          opacity: local < c.transitionUs ? local / c.transitionUs : 1.0,
        ),
      ],
      for (int i = sequenceLength; i < clips.length; i++)
        if (!clips[i].overlayHidden &&
            time >= startUs(i) &&
            time < startUs(i) + clips[i].durationUs)
          (clip: clips[i], localUs: time - startUs(i), opacity: 1.0),
    ];
  }
}

extension PositionedEdits on VideoEdit {
  /// Rebuild gaps from absolute positions. A cut or move never ripples into
  /// unrelated clips. Preserve existing overlays and transitions.
  VideoEdit? positioned(List<TimedClip> items) {
    if (items.isEmpty) return null;
    final main = <TimedClip>[], overlays = <TimedClip>[];
    for (final s in items) {
      final overlay = s.overlay || overlayStarts.containsKey(s.clip.id);
      (overlay ? overlays : main).add(s);
    }
    main.sort((a, b) => a.start.compareTo(b.start));
    final gaps = <String, int>{};
    int end = 0;
    final result = <VideoClip>[];
    for (final s in main) {
      final gap = s.start - end;
      if (gap < 0 && -gap != s.clip.transitionUs)
        throw const FormatException(
          'Video clips need a free space. Trim the clip or move it into a gap.',
        );
      if (gap > 0) gaps[s.clip.id] = gap;
      result.add(s.clip.transition(math.max(0, -gap)));
      end = s.end;
    }
    return VideoEdit(
      {for (final s in items) s.asset.id: s.asset},
      [...result, for (final s in overlays) s.clip.transition(0)],
      overlayStarts: {for (final s in overlays) s.clip.id: s.start},
      gapsUs: gaps,
      drawingEndUs: drawingEndUs,
    );
  }
}
