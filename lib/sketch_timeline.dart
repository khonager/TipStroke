part of 'sketch.dart';

enum PlaybackMode {
  loop,
  once,
  pingPong;

  int position(int elapsed, int length) {
    final end = length - 1;
    return switch (this) {
      loop => elapsed % length,
      once => elapsed.clamp(0, end),
      pingPong => end == 0 ? 0 : end - (elapsed % (2 * end) - end).abs(),
    };
  }
}

typedef RepeatSection = ({int first, int last, int passes, int start, int span});

class _Frame {
  _Frame(this.id, [this.exposure = 1]);
  final String id;
  int exposure;
  ({String end, int passes})? repeat;
  int? sourceTimeUs, durationUs;
}

extension SketchTimeline on Sketch {
  int get onionBefore => _onionBefore;
  int get onionAfter => _onionAfter;
  double get onionOpacity => _onionOpacity;
  void _invalidateNeighbors({int? before, int? after}) {
    for (
      var i = math.max(0, _selectedFrame - (before ?? _onionBefore));
      i <= math.min(frameCount - 1, _selectedFrame + (after ?? _onionAfter));
      i++
    ) {
      for (final l in _layers) {
        if (l.backgroundTiles != null) continue;
        for (final key in l.cels[frameId(i)]?.keys ?? const <int>[]) {
          _touch(key);
        }
      }
    }
  }

  void setOnionPreview(bool enabled) {
    if (enabled == _onionPreview) return;
    _invalidateNeighbors();
    _onionPreview = enabled;
  }

  void setOnionSettings(int before, int after, double opacity) {
    if (before < 0 ||
        before > 6 ||
        after < 0 ||
        after > 6 ||
        !opacity.isFinite ||
        opacity < 0 ||
        opacity > 1)
      throw RangeError('Invalid onion settings');
    if (before == _onionBefore && after == _onionAfter && opacity == _onionOpacity) return;
    if (_onionPreview && (opacity > 0 || _onionOpacity > 0)) {
      _invalidateNeighbors(
        before: math.max(before, _onionBefore),
        after: math.max(after, _onionAfter),
      );
    }
    _onionBefore = before;
    _onionAfter = after;
    _onionOpacity = opacity;
  }

  /// Imports native ids as a single validated timeline prior to filling its cels.
  void configureImportedTimeline(
    List<({String id, int exposure})> frames, {
    required int fps,
    required PlaybackMode mode,
    required int selected,
    Object? repeats,
  }) {
    final metadata = {
      'animationEnabled': true,
      if (repeats != null) 'repeats': repeats,
      'frames': [
        for (final f in frames) {'id': f.id, 'exposure': f.exposure},
      ],
      'fps': fps,
      'mode': mode.name,
      'selected': selected,
    };
    if (frameCount != 1) throw StateError('Import requires a fresh timeline');
    final prior = frameId(0);
    _restoreTimeline(metadata);
    for (final l in _layers) {
      final tiles = l.cels.remove(prior);
      final photo = l.photoPoses.remove(prior);
      l.frameId = frameId(selected);
      if (photo != null) l.photoPoses[l.frameId] = photo;
      if (tiles != null) l.cels[l.frameId] = tiles;
    }
  }

  bool isTimelineBackground(int layer) =>
      _layers[layer].backgroundTiles != null;
  bool setTimelineBackground(int index, bool enabled) {
    if (index < 0 ||
        index >= _layers.length ||
        (!enabled && layerCapabilities(index).sharedSource) ||
        isTimelineBackground(index) == enabled)
      return false;
    cancel();
    final layer = _layers[index];
    final frame = layer.frameId;
    final initial = layer.backgroundTiles;
    final oldPhoto = layer.photo, activePhoto = layer.activePhoto;
    final current = layer.cels[frame];
    final visible = CelTiles.snapshotOf(layer.existingTiles);
    var applied = false;
    void swap() {
      layer.existingTiles.keys.forEach(_touch);
      if (_onionPreview) _invalidateNeighbors();
      if (!applied) {
        if (enabled) layer.photo = activePhoto;
        layer.backgroundTiles = enabled ? visible : null;
        if (!enabled) layer.cels[frame] = current ?? visible;
      } else {
        layer.photo = oldPhoto;
        layer.backgroundTiles = initial;
        if (current == null) {
          layer.cels.remove(frame);
        } else {
          layer.cels[frame] = current;
        }
      }
      applied = !applied;
      layer.existingTiles.keys.forEach(_touch);
      if (_onionPreview) _invalidateNeighbors();
    }

    swap();
    _remember(1, swap);
    return true;
  }

  int get frameCount => _frames.length;
  int get selectedFrame => _selectedFrame;
  String frameId(int index) => _frames[index].id;
  int frameExposure(int index) => _frames[index].exposure;
  int? frameSourceTimeUs(int index) => _frames[index].sourceTimeUs;
  int? frameDurationUs(int index) => _frames[index].durationUs;
  bool setFrameMediaTiming(int index, {int? sourceTimeUs, int? durationUs}) {
    if (index < 0 ||
        index >= frameCount ||
        (sourceTimeUs != null && sourceTimeUs < 0) ||
        (durationUs != null && durationUs <= 0))
      return false;
    final f = _frames[index];
    if (f.sourceTimeUs == sourceTimeUs && f.durationUs == durationUs)
      return false;
    _mediaCoverage = null;
    f.sourceTimeUs = sourceTimeUs;
    f.durationUs = durationUs;
    return true;
  }

  bool get _hasUntimedSequence =>
      _frames.every((frame) => frame.sourceTimeUs == null && frame.durationUs == null);

  void _timeSequenceByExposure() {
    var ticks = 0, startUs = 0;
    for (final frame in _frames) {
      ticks += frame.exposure;
      final endUs = ticks * 1000000 ~/ fps;
      frame.sourceTimeUs = startUs;
      frame.durationUs = endUs - startUs;
      startUs = endUs;
    }
  }

  int drawingFrameAtUs(int timeUs) {
    var low = 0, high = frameCount;
    while (low < high) {
      final mid = (low + high) ~/ 2;
      if ((_frames[mid].sourceTimeUs ?? 0) <= timeUs) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    final index = low - 1;
    if (index < 0) return -1;
    final frame = _frames[index],
        span = frame.durationUs ?? (frame.exposure * 1000000 ~/ fps);
    return timeUs - (frame.sourceTimeUs ?? 0) < span ? index : -1;
  }

  bool moveFrame(int index, int target) => moveFrames(index, index, target);

  bool moveFrames(int index, int last, int target) {
    if ((target >= index && target <= last) ||
        last < index ||
        last >= frameCount ||
        index < 0 ||
        index >= frameCount ||
        target < 0 ||
        target >= frameCount ||
        _frames.any((f) => f.sourceTimeUs != null))
      return false;
    cancel();
    final count = last - index + 1;
    var from = index, to = target < index ? target : target - count + 1;
    void swap() {
      final active = frameId(_selectedFrame);
      if (_onionPreview) _invalidateNeighbors();
      _frameEndTicks = null;
      final block = _frames.sublist(from, from + count);
      _frames.removeRange(from, from + count);
      _frames.insertAll(to, block);
      _selectedFrame = _frames.indexWhere((f) => f.id == active);
      if (_onionPreview) _invalidateNeighbors();
      (from, to) = (to, from);
    }

    swap();
    _remember(1, swap);
    return true;
  }

  int get fps => _fps;
  PlaybackMode get playbackMode => _playbackMode;
  List<int> get _exposureEnds {
    if (_frameEndTicks case final ends?) return ends;
    _repeatSections.clear();
    var tick = 0;
    final ends = <int>[];
    Map<String,int>? indices;
    var last = -1, start = 0, first = 0, passes = 1;
    for (final (i,frame) in _frames.indexed) {
      final repeat=frame.repeat;
      if (_videoEdit == null && i>last && repeat!=null) {
        indices ??= {for(final (j,f) in _frames.indexed) f.id:j};
        final end=indices[repeat.end];
        // An edit can remove an endpoint. Undo restores the original pair.
        if(end!=null && end>i) {
          first=i;
          last=end;
          passes=repeat.passes;
          start=tick;
        }
      }
      tick+=frame.exposure;
      if(i==last){
        final span=tick-start;
        _repeatSections.add((first:first,last:last,passes:passes,start:start,span:span));
        tick+=span*(passes-1);
      }
      ends.add(tick);
    }
    return _frameEndTicks=ends;
  }

  // Repeats extend playback time, without adding cels or moving sound clips.
  RepeatSection? repeatAt(int index) {
    _exposureEnds;
    for(final section in _repeatSections) {
      if(section.first>index)break;
      if(section.last>=index)return section;
    }
    return null;
  }

  bool setSectionRepeat(int first,int last,int passes) {
    if(_videoEdit!=null || first<0 || last>=frameCount || first>=last || passes<1 || passes>99)return false;
    _exposureEnds;
    for(final section in _repeatSections){
      if(first<=section.last && last>=section.first && (first!=section.first || last!=section.last))return false;
    }
    final start=_frames[first];
    var next=passes==1 ? null : (end:frameId(last),passes:passes);
    if(start.repeat==next)return false;
    void swap(){
      final old=start.repeat;
      start.repeat=next;
      next=old;
      _frameEndTicks=null;
    }
    swap();
    _remember(1,swap);
    return true;
  }

  Iterable<int> get playbackFrames sync* {
    _exposureEnds;
    var i=0;
    for(final s in _repeatSections){
      while(i<s.first){yield i++;}
      for(var pass=0;pass<s.passes;pass++){
        for(var f=s.first;f<=s.last;f++){yield f;}
      }
      i=s.last+1;
    }
    while(i<frameCount){yield i++;}
  }

  int get playbackFrameCount {
    _exposureEnds;
    return frameCount+_repeatSections.fold<int>(0,(n,s)=>n+(s.passes-1)*(s.last-s.first+1));
  }

  int sourceTick(int position) {
    _exposureEnds;
    for(final s in _repeatSections){
      if(position<s.start)break;
      if(position<s.start+s.span*s.passes)return s.start+(position-s.start)%s.span;
    }
    return position;
  }

  int get totalTicks => _exposureEnds.last;
  int tickAtFrame(int index) {
    RangeError.checkNotNegative(index, 'index');
    return index == 0 ? 0 : _exposureEnds[math.min(index, frameCount) - 1];
  }

  int playbackPosition(int tick) => playbackMode.position(tick, totalTicks);

  int frameAtPlaybackTick(int tick) {
    final position = sourceTick(playbackPosition(tick));
    final ends = _exposureEnds;
    var low = 0, high = ends.length - 1;
    while (low < high) {
      final middle = (low + high) ~/ 2;
      if (position < ends[middle]) {
        high = middle;
      } else {
        low = middle + 1;
      }
    }
    return low;
  }

  Future<void>? prepareFrame(int index, bool Function() stillNeeded) {
    final id = frameId(index);
    final cold = [
      for (final layer in _layers)
        if (layer.backgroundTiles == null)
          if (layer.cels[id] case final CelTiles tiles)
            if (tiles.needsPreparation) tiles,
    ];
    return cold.isEmpty ? null : CelTiles.prepareFrame(cold, stillNeeded);
  }

  bool selectFrame(int index) {
    if (index < 0 ||
        index >= frameCount ||
        (index == _selectedFrame && _layers.first.frameId == frameId(index)))
      return false;
    cancel();
    if (_onionPreview) _invalidateNeighbors();
    final id = frameId(index);
    _preparedFillRevision = null;
    final sourceVideo = _videoEdit != null || previewBase != null;
    for (final layer in _layers) {
      if (layer.backgroundTiles != null && !sourceVideo) {
        // Shared artwork stays on screen. Changed cels and onion ghosts still
        // invalidate their own tiles, including wherever they overlap it.
        layer.frameId = id;
        continue;
      }
      final previous = layer.existingTiles;
      layer.frameId = id;
      final next = layer.existingTiles;
      if (sourceVideo || layer.photo != null || identical(layer, _motionLayer)) {
        previous.keys.forEach(_touch);
        next.keys.forEach(_touch);
      } else if (!identical(previous, next)) {
        // A duplicated cel shares immutable tile buffers until its first edit.
        // The same buffer at the same coordinate has the same display pixels.
        for (final key in previous.keys) {
          final prior = CelTiles.identityOf(previous, key);
          final after = CelTiles.identityOf(next, key);
          if (!identical(prior, after)) _touch(key);
        }
        for (final key in next.keys) {
          if (!previous.containsKey(key)) _touch(key);
        }
      }
      if (previous is CelTiles && !identical(previous, next)) previous.evict();
    }
    _selectedFrame = index;
    if (_onionPreview) _invalidateNeighbors();
    selection = null;
    return true;
  }

  bool addFrame({bool duplicate = false, int? after}) => _insertFrames(
    (after ?? _selectedFrame) + 1,
    duplicate ? _selectedFrame : null,
    1,
  );

  bool duplicateFrames(int first, int last) {
    if (videoEdit != null || first < 0 || last < first || last >= frameCount)
      return false;
    return _insertFrames(last + 1, first, last - first + 1);
  }

  bool _insertFrames(int index, int? source, int count) {
    if (index < 1 || index > frameCount || frameCount + count > 10000)
      return false;
    cancel();
    final original = _selectedFrame;
    final ids = _frames.map((f) => f.id).toSet();
    final added = <_Frame>[];
    final cels = <(_Layer, String), Map<int, Uint32List>>{};
    final poses = <(_Layer, String), PhotoLayer>{};
    for (var n = 0; n < count; n++) {
      String id;
      do {
        id = 'frame-${++_frameSerial}';
      } while (!ids.add(id));
      if (source == null) {
        added.add(_Frame(id));
        continue;
      }
      final i = source + n;
      added.add(_Frame(id, _frames[i].exposure));
      for (final (j, layer) in _layers.indexed) {
        final pose = photoAtFrame(j, i);
        if (pose != null) poses[(layer, id)] = pose;
        final tiles = layer.cels[frameId(i)];
        if (!isTimelineBackground(j) && tiles != null && tiles.isNotEmpty) {
          cels[(layer, id)] = CelTiles.snapshotOf(tiles);
        }
      }
    }
    bool present = false;
    void swap() {
      _frameEndTicks = null;
      if (present) {
        selectFrame(original >= index ? original + count : original);
        _frames.removeRange(index, index + count);
        _selectedFrame = original;
        for (final (layer, id) in poses.keys) {
          layer.photoPoses.remove(id);
        }
        for (final (layer, id) in cels.keys) {
          layer.cels.remove(id);
        }
      } else {
        _frames.insertAll(index, added);
        if (_selectedFrame >= index) _selectedFrame += count;
        poses.forEach((key, pose) => key.$1.photoPoses[key.$2] = pose);
        cels.forEach((key, tiles) => key.$1.cels[key.$2] = tiles);
        selectFrame(index);
      }
      present = !present;
    }

    // Adding frames leaves every existing cel intact. Duplicates start flat.
    final previous = _strokes;
    swap();
    _remember(Sketch._sharedCelHistoryWeight(cels.values), swap);
    if (previous.lastOrNull?.revision == artworkRevision - 1) {
      _strokes = previous;
      previous.last.revision = artworkRevision;
    }
    return true;
  }

  bool deleteFrame() => deleteFrames({frameId(_selectedFrame)});

  /// Remove a set of drawings as one edit. Keep the timing of video drawings
  /// absolute and let ordinary animation holds close up around the cut.
  bool deleteFrames(Set<String> ids) {
    if (ids.isEmpty || ids.length >= frameCount || liveRecording) return false;
    final removed = <int, _Frame>{
      for (final (i, frame) in _frames.indexed)
        if (ids.contains(frame.id)) i: frame,
    };
    if (removed.length != ids.length) return false;
    cancel();
    final original = _selectedFrame, originalTimeUs = videoPositionUs;
    var target = original;
    while (removed.containsKey(target)) {
      target++;
    }
    if (target == frameCount) {
      target = original;
      while (removed.containsKey(target)) {
        target--;
      }
    }
    final deleted = removed.values.map((f) => f.id).toSet();
    final cels = <(_Layer, String), Map<int, Uint32List>>{};
    final poses = <(_Layer, String), PhotoLayer>{};
    var present = true;
    void swap() {
      if (_onionPreview) _invalidateNeighbors();
      if (present) {
        selectFrame(target);
        final keep = frameId(target);
        _frames.removeWhere((f) => deleted.contains(f.id));
        _selectedFrame = _frames.indexWhere((f) => f.id == keep);
        for (final layer in _layers) {
          for (final id in deleted) {
            final pose = layer.photoPoses.remove(id);
            if (pose != null) poses[(layer, id)] = pose;
            final tiles = layer.cels.remove(id);
            if (tiles != null) cels[(layer, id)] = tiles;
          }
        }
      } else {
        final keep = frameId(_selectedFrame);
        final remaining = _frames.iterator;
        final restored = <_Frame>[];
        final count = frameCount + removed.length;
        for (var i = 0; i < count; i++) {
          if (removed[i] case final frame?) {
            restored.add(frame);
          } else {
            remaining.moveNext();
            restored.add(remaining.current);
          }
        }
        _frames
          ..clear()
          ..addAll(restored);
        _selectedFrame = _frames.indexWhere((f) => f.id == keep);
        poses.forEach((key, pose) => key.$1.photoPoses[key.$2] = pose);
        cels.forEach((key, tiles) => key.$1.cels[key.$2] = tiles);
        selectFrame(original);
      }
      _frameEndTicks = null;
      if (_onionPreview) _invalidateNeighbors();
      _updateDrawingEnd();
      if (videoEdit case final edit?) {
        final targetUs = present && target != original
            ? (_frames[_selectedFrame].sourceTimeUs ?? 0)
            : originalTimeUs;
        _videoPositionUs = targetUs.clamp(0, edit.durationUs - 1);
        _syncVideoCel();
      }
      present = !present;
    }

    swap();
    _remember(_retainedCelWeight(cels.values), swap);
    return true;
  }

  int _retainedCelWeight(Iterable<Map<int, Uint32List>> cels) {
    final buffers = Set<TypedData>.identity();
    for (final cel in cels) {
      buffers.addAll(cel is CelTiles ? cel.retainedData : cel.values);
    }
    final bytes = buffers.fold<int>(0, (n, data) => n + data.lengthInBytes);
    const tileBytes = Sketch.tilePixels * 4;
    return (bytes + tileBytes - 1) ~/ tileBytes + Sketch._sharedCelHistoryWeight(cels);
  }

  bool copyCelToLayer({bool move = false}) {
    if (layerCount >= Sketch.maxLayers || !mediaDrawingActive) return false;
    final src = _layers[_active];
    if (src.photo != null || src.vectorSource != null || move && src.locked) return false;
    cancel();
    final frame = frameId(_selectedFrame);
    final background = src.backgroundTiles != null;
    final original = src.tiles;
    final empty = <int, Uint32List>{};
    final dst = _Layer(name: '${src.name} cel')..frameId = frame;
    dst.cels[frame] = CelTiles.snapshotOf(original);
    return _insertLayer(
      dst,
      onToggle: (adding) {
        if (!move) return;
        final restored = adding ? empty : original;
        if (background) {
          src.backgroundTiles = restored;
        } else {
          src.cels[frame] = restored;
        }
        original.keys.forEach(_touch);
      },
    );
  }

  bool setExposure(int ticks) =>
      setFrameDurations(_selectedFrame, _selectedFrame, ticks);

  bool setFrameDurations(int first, int last, int ticks) {
    if (ticks < 1 ||
        ticks > 600 ||
        first < 0 ||
        last >= frameCount ||
        last < first)
      return false;
    final changed = _frames
        .sublist(first, last + 1)
        .where((f) => f.exposure != ticks)
        .toList();
    if (changed.isEmpty) return false;
    final next = List.filled(changed.length, ticks);
    void swap() {
      _frameEndTicks = null;
      for (final (i, frame) in changed.indexed) {
        final old = frame.exposure;
        frame.exposure = next[i];
        next[i] = old;
      }
    }

    swap();
    _remember(1, swap);
    return true;
  }

  bool setFps(int value) {
    if (value < 1 || value > 60 || value == _fps) return false;
    var next = value;
    void swap() {
      final old = _fps;
      _fps = next;
      next = old;
    }

    swap();
    _remember(1, swap);
    return true;
  }

  bool setPlaybackMode(PlaybackMode mode) {
    if (mode == _playbackMode) return false;
    var next = mode;
    void swap() {
      final old = _playbackMode;
      _playbackMode = next;
      next = old;
    }

    swap();
    _remember(1, swap);
    return true;
  }

  bool get hasAnimationTimeline {
    final frame = _frames.first;
    return sounds.isNotEmpty ||
        _explicitTimeline ||
        guides.takes.isNotEmpty ||
        frameCount > 1 ||
        _videoEdit != null ||
        frame.id != 'frame-1' ||
        frame.exposure != 1 ||
        frame.sourceTimeUs != null ||
        frame.durationUs != null ||
        _fps != 12 ||
        _playbackMode != PlaybackMode.loop ||
        _onionBefore != 1 ||
        _onionAfter != 1 ||
        _onionOpacity != .3 ||
        _layers.any((l) => l.backgroundTiles != null && l.vectorSource == null);
  }

  List<Map<String,dynamic>> get _savedRepeats {
    _exposureEnds;
    return [for(final s in _repeatSections)
      {'first':frameId(s.first),'last':frameId(s.last),'passes':s.passes}];
  }

  Map<String, dynamic> get _timelineMetadata => {
    if (_savedRepeats case final rows when rows.isNotEmpty) 'repeats': rows,
    if (sounds.isNotEmpty) 'sounds': [for (final s in sounds) s.json],
    if (_explicitTimeline) 'animationEnabled': true,
    if (guides.takes.isNotEmpty) 'motionGuides': [for (final take in guides.takes) take.json],
    if (_videoEdit != null) 'videoEdit': _videoEdit!.json,
    if (_videoEdit != null) 'videoPositionUs': _videoPositionUs,
    'fps': _fps,
    'mode': _playbackMode.name,
    'onionBefore': _onionBefore,
    'onionAfter': _onionAfter,
    'onionOpacity': _onionOpacity,
    'selected': _selectedFrame,
    'frames': [
      for (final f in _frames)
        {
          'id': f.id,
          'exposure': f.exposure,
          if (f.sourceTimeUs != null) 'sourceTimeUs': f.sourceTimeUs,
          if (f.durationUs != null) 'durationUs': f.durationUs,
        },
    ],
  };

  void _restoreTimeline(Map<String, dynamic>? data) {
    _mediaCoverage = null;
    guides.reset();
    guides._takes = List.unmodifiable([
      for (final take in data?['motionGuides'] as List? ?? const [])
        GuideTake.read(take as Map<String, dynamic>),
    ]);
    _explicitTimeline = data?['animationEnabled'] == true;
    final rawSounds = data?['sounds'] as List? ?? const [];
    if (rawSounds.length > 1000) throw const FormatException('Too many sounds');
    _sounds = List.unmodifiable(rawSounds.map((s) => TimedClip.read(s)));
    if (_sounds.map((s) => s.clip.id).toSet().length != _sounds.length ||
        _sounds.any((s) => s.asset.kind != 'audio' && s.asset.kind != 'video'))
      throw const FormatException('Invalid sound track');
    final rawVideo = data?['videoEdit'];
    _videoEdit = rawVideo == null
        ? null
        : VideoEdit.fromJson(rawVideo as Map<String, dynamic>);
    _videoPositionUs = (data?['videoPositionUs'] ?? 0) as int;
    if (_videoPositionUs < 0 ||
        _videoPositionUs >= (_videoEdit?.durationUs ?? 1))
      throw const FormatException('Invalid media cursor');
    final frames = <_Frame>[];
    final ids = <String>{};
    for (final item
        in (data?['frames'] ??
                [
                  {'id': 'frame-1', 'exposure': 1},
                ])
            as List) {
      final id = item['id'], hold = item['exposure'];
      if (id is! String ||
          id.isEmpty ||
          id.length > 128 ||
          !ids.add(id) ||
          hold is! int ||
          hold < 1 ||
          hold > 600)
        throw const FormatException('Invalid frame');
      final start = item['sourceTimeUs'], duration = item['durationUs'];
      if (start != null && (start is! int || start < 0) ||
          duration != null && (duration is! int || duration <= 0))
        throw const FormatException('Invalid frame time');
      final frame = _Frame(id, hold);
      frame.sourceTimeUs = start as int?;
      frame.durationUs = duration as int?;
      frames.add(frame);
    }
    if (data?['repeats'] case final rows?) {
      if (rows is! List || rows.length>frames.length~/2) throw const FormatException('Invalid repeat sections');
      final indices={for(final (i,f) in frames.indexed) f.id:i};
      var previous=-1;
      for(final row in rows) {
        if(row is! Map)throw const FormatException('Invalid repeat section');
        final first=indices[row['first']],last=indices[row['last']],passes=row['passes'];
        if(first==null || last==null || first<=previous || first>=last || passes is! int || passes<2 || passes>99) {
          throw const FormatException('Invalid repeat section');
        }
        frames[first].repeat=(end:frames[last].id,passes:passes);
        previous=last;
      }
    }
    final fps = data?['fps'] ?? 12, selected = data?['selected'] ?? 0;
    if (frames.isEmpty ||
        frames.length > 10000 ||
        fps is! int ||
        fps < 1 ||
        fps > 60 ||
        selected is! int ||
        selected < 0 ||
        selected >= frames.length)
      throw const FormatException('Invalid animation');
    final mode = PlaybackMode.values.byName(
      (data?['mode'] ?? 'loop') as String,
    );
    _frameEndTicks = null;
    _frames
      ..clear()
      ..addAll(frames);
    _onionBefore = ((data?['onionBefore'] ?? 1) as int).clamp(0, 6);
    _onionAfter = ((data?['onionAfter'] ?? 1) as int).clamp(0, 6);
    _onionOpacity = ((data?['onionOpacity'] ?? .3) as num).toDouble().clamp(
      0,
      1,
    );
    _fps = fps;
    if (_videoEdit != null && _hasUntimedSequence) _timeSequenceByExposure();
    _selectedFrame = selected;
    _playbackMode = mode;
  }
}

enum RecordingTiming { fitRange, realTime }

typedef RevealPoint = ({
  Offset point,
  double pressure,
  double tilt,
  double direction,
  int micros,
  double speed,
});

class _RevealCapture {
  _RevealCapture(this.start, this.end, this.timing);
  final int start, end;
  final RecordingTiming timing;
  final watch = Stopwatch();
  final points = <RevealPoint>[];
  final diameters = <int, double>{};
  double? lastDiameter;
}

extension StrokeReveal on Sketch {
  bool get revealArmed => _capture != null;
  bool get wetStroke => _before != null && _last != null;

  /// Replace only the in-flight raster edit. Recorded reveals keep the gesture's
  /// original timestamps and contact values when their outline changes on hold.
  void replaceProvisionalStroke(
    List<RevealPoint> samples, {
    double canvasScale = 1,
  }) {
    if (!wetStroke || samples.isEmpty) return;
    final first = samples.first;
    strokeSpeed = first.speed;
    _desk?.clear();
    start(
      first.point,
      first.pressure,
      first.tilt,
      first.direction,
      desk: _desk,
      canvasScale: canvasScale,
    );
    for (final s in samples.skip(1)) {
      strokeSpeed = s.speed;
      extend(s.point, s.pressure, s.tilt, s.direction);
    }
    _capture?.points
      ?..clear()
      ..addAll(samples);
  }

  bool get canRecordStrokeReveal => activeLayerVisible &&
      !isLayerLocked(_active) && mediaDrawingActive &&
      !isTimelineBackground(_active) && layerPhoto(_active) == null;

  void armStrokeReveal(int end, RecordingTiming timing) {
    if (end < _selectedFrame ||
        end >= frameCount ||
        !canRecordStrokeReveal)
      throw StateError('Select a visible drawing layer and frame range.');
    cancel();
    _capture = _RevealCapture(_selectedFrame, end, timing);
  }

  void cancelReveal() {
    _capture = null;
  }

  void _captureInput(
    Offset point,
    double pressure,
    double tilt,
    double direction, {
    bool first = false,
  }) {
    final gesture = _pendingStroke;
    if (gesture != null) {
      if (gesture.length >= 8192) {
        _pendingStroke = null;
      } else {
        gesture.add(point, pressure, tilt, direction, strokeSpeed, _strokeDiameter);
      }
    }
    final capture = _capture;
    if (capture == null) return;
    if (first) {
      capture.points.clear();
      capture.diameters.clear();
      capture.lastDiameter = null;
      capture.watch
        ..reset()
        ..start();
    }
    if (capture.lastDiameter != _strokeDiameter) {
      capture.diameters[capture.points.length] = _strokeDiameter;
      capture.lastDiameter = _strokeDiameter;
    }
    capture.points.add((
      point: point,
      pressure: pressure,
      tilt: tilt,
      direction: direction,
      micros: first ? 0 : capture.watch.elapsedMicroseconds,
      speed: strokeSpeed,
    ));
  }

  Sketch _revealBrush() {
    final scratch = Sketch(width: width, height: height)
      ..size = size
      ..tool = tool
      ..pixelTip = pixelTip
      ..usePixelEraser = usePixelEraser
      .._pixelOpacity = _pixelOpacity
      ..nib = nib
      ..libraryBrush = libraryBrush
      ..eraserBrush = eraserBrush
      ..tips = tips
      ..smudgeStrength = smudgeStrength
      ..color = color;
    scratch.aids.mirrorCopies = aids.mirrorCopies;
    scratch.aids.mirrorCenter = aids.mirrorCenter;
    return scratch;
  }

  bool recordStrokeReveal(
    List<RevealPoint> samples,
    int start,
    int end,
    RecordingTiming timing, {
    double? diameter,
    Map<int, double>? diameters,
  }) {
    if (samples.isEmpty ||
        start < 0 ||
        end >= frameCount ||
        start > end ||
        !canRecordStrokeReveal)
      return false;
    final layer = _layers[_active];
    final keepAlpha = layer.alphaLocked || layer.reference;
    if (keepAlpha && tool == DrawingTool.eraser) return false;
    final scratch = _revealBrush()..size = diameter ?? size;
    scratch.aids.paintInside = aids.paintInside && !keepAlpha;
    scratch.region = region;
    if (scratch.aids.paintInside)
      scratch._layers.first.tiles.addAll(_layers[_active].tiles);
    final first = samples.first;
    scratch.start(first.point, first.pressure, first.tilt, first.direction);
    var cursor = 1;
    final duration = math.max(1, samples.last.micros - first.micros);
    final generated = <String, Map<int, Uint32List>>{};
    for (var i = start; i <= end; i++) {
      final cutoff =
          first.micros +
          (i == end
              ? duration
              : timing == RecordingTiming.fitRange
              ? duration * (i - start + 1) ~/ (end - start + 1)
              : math.min(duration, (i - start + 1) * 1000000 ~/ fps));
      scratch._before = {};
      while (cursor < samples.length && samples[cursor].micros <= cutoff) {
        if (diameters?[cursor] case final d?) scratch._resizeStroke(d);
        final p = samples[cursor++];
        scratch.strokeSpeed = p.speed;
        scratch.extend(p.point, p.pressure, p.tilt, p.direction);
      }
      final outlineLength = scratch._bubbleOutline?.length;
      final last = samples[cursor - 1];
      final lastPressure = scratch._pressure,
          lastTilt = scratch._tilt,
          lastPosition = scratch._last;
      scratch._before = {};
      if (cursor < samples.length && last.micros < cutoff) {
        final next = samples[cursor],
            amount = (cutoff - last.micros) / (next.micros - last.micros);
        scratch.strokeSpeed = last.speed;
        scratch.extend(
          Offset.lerp(last.point, next.point, amount)!,
          last.pressure,
          last.tilt,
          last.direction,
        );
      }
      if (i == end) {
        scratch._finishPendingMark();
        scratch._closeBubble();
      }
      if (outlineLength != null && scratch._bubbleOutline != null) {
        scratch._bubbleOutline!.length = outlineLength;
      }
      generated[frameId(i)] = Map.of(scratch._layers.first.tiles);
      scratch._swapTileMap(scratch._layers.first.tiles, scratch._before!);
      scratch._last = lastPosition;
      scratch._pressure = lastPressure;
      scratch._tilt = lastTilt;
    }
    if (keepAlpha) {
      var changed = false;
      for (final entry in generated.entries.toList()) {
        final prior = layer.cels[entry.key] ?? const <int, Uint32List>{};
        final masked = CelTiles.snapshotOf(prior);
        for (final tile in entry.value.entries) {
          final base = prior[tile.key];
          if (base == null) continue;
          Uint32List? edited;
          for (var i = 0; i < Sketch.tilePixels; i++) {
            final coverage = tile.value[i] >>> 24;
            if (coverage == 0 || base[i] >>> 24 == 0) continue;
            final value = Sketch._preserveAlpha(base[i], Sketch.blend(base[i], tile.value[i], 1));
            if (base[i] == value) continue;
            (edited ??= Uint32List.fromList(base))[i] = value;
          }
          if (edited != null) {
            masked[tile.key] = edited;
            changed = true;
          }
        }
        generated[entry.key] = masked;
      }
      if (!changed) return false;
    }
    void swap() {
      selectFrame(start);
      layer.tiles.keys.forEach(_touch);
      for (final id in generated.keys.toList()) {
        final prior = layer.cels[id] ?? {};
        layer.cels[id] = generated[id]!;
        generated[id] = prior;
      }
      layer.tiles.keys.forEach(_touch);
      if (_onionPreview) _invalidateNeighbors();
    }

    final nextWeight = _retainedCelWeight(generated.values);
    swap();
    _remember(math.max(nextWeight, _retainedCelWeight(generated.values)), swap);
    return true;
  }
}

typedef MotionSample = ({int micros, PhotoLayer pose});

extension ImageMotion on Sketch {
  Future<bool> recordImageMotion(
    List<MotionSample> samples,
    int start,
    int end,
    RecordingTiming timing,
  ) async {
    if (samples.length < 2 ||
        start != selectedFrame ||
        start >= end ||
        end >= frameCount)
      return false;
    final layer = _layers[_active];
    if (layer.activePhoto == null ||
        layer.locked ||
        !layer.shown ||
        !mediaDrawingActive)
      return false;
    final startId = frameId(start), w = width, h = height, layerIndex = _active;
    final ids = [for (var i = start; i <= end; i++) frameId(i)];
    final nextTiles = <String, Map<int, Uint32List>>{};
    final nextPoses = <String, PhotoLayer?>{};
    // Keep at most 16 MiB of finished raw motion tiles before storing later
    // cels in the same compressed, editable format used on reopen.
    final celBudget = AnimationCelBudget();
    var cursor = 0;
    final duration = math.max(1, samples.last.micros - samples.first.micros);
    final source = samples.first.pose;
    final image = samples.every((sample) => source.hasSameArtwork(sample.pose))
        ? await source.recordArtwork()
        : null;
    try {
      for (var i = 0; i < ids.length; i++) {
        final wanted =
            samples.first.micros +
            (timing == RecordingTiming.fitRange
                ? duration * i ~/ math.max(1, ids.length - 1)
                : i * 1000000 ~/ fps);
        while (cursor + 1 < samples.length &&
            samples[cursor + 1].micros <= wanted) {
          cursor++;
        }
        final a = samples[cursor],
            b = samples[math.min(cursor + 1, samples.length - 1)];
        final t = ((wanted - a.micros) / math.max(1, b.micros - a.micros))
            .clamp(0.0, 1.0);
        final pose = a.pose.interpolateMotion(b.pose, t);
        final previous = i == 0 ? null : nextPoses[ids[i - 1]];
        if (previous != null && pose.rendersSamePose(previous)) {
          nextTiles[ids[i]] = CelTiles.snapshotOf(nextTiles[ids[i - 1]]!);
        } else {
          final tiles = await pose.render(w, h, Sketch.tileSize, artwork: image);
          final cel = {
            for (final e in tiles.entries)
              (e.key ~/ columns) * Sketch._stride + e.key % columns: e.value,
          };
          nextTiles[ids[i]] = await celBudget.retain(cel);
        }
        nextPoses[ids[i]] = pose;
      }
    } finally {
      image?.dispose();
    }
    if (w != width ||
        h != height ||
        _active != layerIndex ||
        _layers[_active] != layer ||
        layer.locked ||
        end >= frameCount)
      return false;
    for (var i = 0; i < ids.length; i++) {
      if (frameId(start + i) != ids[i]) return false;
    }
    final shared = layer.backgroundTiles != null;
    Map<int, Uint32List>? alternateBackground;
    void swap() {
      selectFrame(_frames.indexWhere((f) => f.id == startId));
      layer.tiles.keys.forEach(_touch);
      if (shared) {
        final previous = layer.backgroundTiles;
        layer.backgroundTiles = alternateBackground;
        alternateBackground = previous;
      }
      for (final id in ids) {
        final old = layer.cels[id] ?? {};
        layer.cels[id] = nextTiles[id]!;
        nextTiles[id] = old;
        final prior = layer.photoPoses.remove(id);
        final pose = nextPoses[id];
        if (pose != null) layer.photoPoses[id] = pose;
        nextPoses[id] = prior;
      }
      layer.tiles.keys.forEach(_touch);
      if (_onionPreview) _invalidateNeighbors();
    }

    final nextWeight = _retainedCelWeight(nextTiles.values);
    swap();
    final previousWeight = _retainedCelWeight([
      ...nextTiles.values,
      if (alternateBackground != null) alternateBackground!,
    ]);
    _remember(math.max(nextWeight, previousWeight), swap);
    return true;
  }
}

class _LiveRecording {
  _LiveRecording(this.start);
  final int start;
  final edits = <_Edit>[];
}

extension LiveAnimation on Sketch {
  bool get liveRecording => _live != null;
  bool startLiveRecording() {
    if (_live != null ||
        layerCount >= Sketch.maxLayers ||
        layerPhoto(_active) != null ||
        (tool != DrawingTool.pen && tool != DrawingTool.pencil) ||
        _last != null ||
        videoEdit != null)
      return false;
    cancelReveal();
    _live = _LiveRecording(_selectedFrame);
    addLayer();
    _layers[_active].name = 'Live drawing';
    return true;
  }

  // Carry committed pixels forward and continue an in-flight stroke at its last
  // delivered sample. The new cel shares untouched tile buffers with its predecessor.
  bool advanceLiveRecording(Duration elapsed) {
    final session = _live;
    if (session == null) return false;
    final target = math.min(
      9999,
      session.start + elapsed.inMicroseconds * fps ~/ 1000000,
    );
    if (_selectedFrame >= target) return false;
    final layer = _layers[_active];
    final last = _last, pressure = _pressure, tilt = _tilt;
    if (last != null) finish();
    while (_selectedFrame < target) {
      final carried = CelTiles.snapshotOf(layer.existingTiles);
      if (_selectedFrame + 1 == frameCount) {
        if (!addFrame()) break;
      } else {
        selectFrame(_selectedFrame + 1);
      }
      final id = layer.frameId;
      var other = carried;
      void swap() {
        final old = layer.cels[id] ?? {};
        if (layer.frameId == id) {
          for (final key in {...old.keys, ...other.keys}) {
            _touch(key);
          }
        }
        layer.cels[id] = other;
        other = old;
      }

      swap();
      _remember(1, swap);
    }
    if (last != null) {
      _before = {};
      _last = last;
      _pressure = pressure;
      _tilt = tilt;
    }
    return true;
  }

  bool stopLiveRecording() {
    final session = _live;
    if (session == null) return false;
    if (_last != null) finish();
    _live = null;
    bool applied = true;
    final end = _selectedFrame;
    _remember(session.edits.fold<int>(0, (n, e) => n + e.weight), () {
      for (final e in applied ? session.edits.reversed : session.edits) {
        e.swap();
      }
      selectFrame(applied ? session.start : math.min(frameCount - 1, end));
      applied = !applied;
    });
    return true;
  }
}

typedef DrawingSpan = ({int startUs, int endUs});

// Stored tick boundaries round down to whole microseconds.
int _drawingTickAt(int positionUs, int fps) =>
    ((positionUs + 1) * fps - 1) ~/ 1000000;

int _drawingHoldUs(int startUs, int ticks, int fps) {
  final startTick = _drawingTickAt(startUs, fps);
  final gridStart = startTick * 1000000 ~/ fps;
  return (startTick + ticks) * 1000000 ~/ fps - gridStart;
}

class DrawingCoverage {
  DrawingCoverage._(this.spans, this.painted, this.durationUs);

  final List<DrawingSpan> spans;
  final Set<String> painted;
  final int durationUs;

  int? nextUndrawn(int positionUs, int fps) {
    int? firstGap(int cursor) {
      // Adjacent painted holds have already been merged. If the cursor is
      // inside a painted span, its end is the first possible gap.
      var low = 0, high = spans.length;
      while (low < high) {
        final mid = (low + high) ~/ 2;
        if (spans[mid].endUs <= cursor) {
          low = mid + 1;
        } else {
          high = mid;
        }
      }
      if (low < spans.length && spans[low].startUs <= cursor) {
        cursor = spans[low].endUs;
      }
      return cursor < durationUs ? cursor : null;
    }

    final nextTick = (_drawingTickAt(positionUs, fps) + 1) * 1000000 ~/ fps;
    return firstGap(math.max(positionUs + 1, nextTick)) ?? firstGap(0);
  }
}

extension MediaDrawings on Sketch {
  // Timeline paint keeps its own time when media is moved or shortened.
  void _updateDrawingEnd() {
    final edit = _videoEdit;
    if (edit == null) return;
    final last = _frames.last;
    final end = (last.sourceTimeUs ?? 0) +
        (last.durationUs ?? last.exposure * 1000000 ~/ fps);
    final floor = frameCount == 1 && (last.sourceTimeUs ?? 0) == 0 &&
        frameHoldTicks(0) == 1 ? 0 : end.clamp(0, maxVideoUs);
    _videoEdit = edit.withDrawingEnd(floor);
    _videoPositionUs = math.min(_videoPositionUs, _videoEdit!.durationUs - 1);
    _mediaCoverage = null;
  }

  bool appendMediaDrawing({bool duplicate = false}) {
    final end = _videoEdit?.durationUs;
    if (end == null) return false;
    final duration = _drawingHoldUs(end, 1, fps);
    if (end + duration > maxVideoUs) return false;
    return _addMediaDrawingAt(end, end, duplicate: duplicate, durationUs: duration);
  }

  bool get mediaDrawingActive => _videoEdit == null || _covered;
  bool get _hasActiveCel =>
      mediaDrawingActive || _layers[_active].backgroundTiles != null;

  bool stepVideoDrawing({required bool forward}) {
    final edit = videoEdit;
    if (edit == null) return false;
    final cursor = videoPositionUs;
    var tick = _drawingTickAt(cursor, fps);
    if (forward) {
      tick++;
    } else if (tick * 1000000 ~/ fps == cursor) {
      tick--;
    }
    return seekVideo(tick * 1000000 ~/ fps);
  }

  int frameHoldTicks(int index) {
    final us = _frames[index].durationUs;
    return _videoEdit == null || us == null
        ? frameExposure(index)
        : math.max(1, (us * fps / 1000000).round());
  }

  DrawingCoverage get drawingCoverage {
    final cached = _mediaCoverage;
    if (cached != null) return cached;
    final painted = <String>{};
    for (final layer in _layers) {
      if (layer.backgroundTiles != null) continue;
      painted.addAll(layer.photoPoses.keys);
      for (final cel in layer.cels.entries) {
        if (cel.value.isNotEmpty) painted.add(cel.key);
      }
    }
    final spans = <DrawingSpan>[];
    final duration = _videoEdit?.durationUs ?? 0;
    for (var i = 0; i < frameCount; i++) {
      final frame = _frames[i];
      if (!painted.contains(frame.id)) continue;
      final start = (frame.sourceTimeUs ?? 0).clamp(0, duration);
      final next = i + 1 == frameCount
          ? duration
          : (_frames[i + 1].sourceTimeUs ?? 0);
      final hold = frame.durationUs ?? frame.exposure * 1000000 ~/ fps;
      final end = math.min(start + hold, math.min(next, duration));
      if (start >= end) continue;
      if (spans.isNotEmpty && spans.last.endUs == start) {
        spans.last = (startUs: spans.last.startUs, endUs: end);
      } else {
        spans.add((startUs: start, endUs: end));
      }
    }
    return _mediaCoverage = DrawingCoverage._(
      List.unmodifiable(spans),
      Set.unmodifiable(painted),
      duration,
    );
  }

  void _syncVideoCel() {
    final slot = drawingFrameAtUs(_videoPositionUs);
    final covered = _videoEdit == null || slot >= 0;
    if (covered != _covered) {
      // A video gap hides ghosts even on tiles the current cel never painted.
      if (_onionPreview) _invalidateNeighbors();
      for (final layer in _layers) {
        if (layer.backgroundTiles == null) layer.existingTiles.keys.forEach(_touch);
      }
      _covered = covered;
    }
    if (_videoEdit != null && slot >= 0) selectFrame(slot);
  }

  bool _ensureWritableVideoCel() {
    if (_hasActiveCel) return true;
    final cursor = _videoPositionUs;
    final tick = _drawingTickAt(cursor, fps);
    final grid = tick * 1000000 ~/ fps;
    final tickEnd = (tick + 1) * 1000000 ~/ fps;
    final hasMarker = _frames.any(
      (f) => (f.sourceTimeUs ?? 0) >= grid && (f.sourceTimeUs ?? 0) <= cursor,
    );
    // A short, imported hold may end within a grid cell. Preserve that drawing.
    final start = hasMarker ? cursor : grid;
    return _addMediaDrawingAt(start, cursor, durationUs: tickEnd - start) &&
        mediaDrawingActive;
  }

  bool addMediaDrawing({bool duplicate = false}) {
    final media = videoEdit;
    if (media == null) return false;
    final tick = (_videoPositionUs * fps / 1000000).round();
    final us = (tick * 1000000 ~/ fps).clamp(0, media.durationUs - 1);
    return _addMediaDrawingAt(us, us, duplicate: duplicate);
  }

  bool _addMediaDrawingAt(
    int us,
    int cursor, {
    bool duplicate = false,
    int? durationUs,
  }) {
    final media = videoEdit;
    if (media == null || frameCount >= 10000) return false;
    final existing = _frames.indexWhere(
      (f) => f.sourceTimeUs == us || (f.sourceTimeUs == null && us == 0),
    );
    if (existing >= 0) {
      seekVideo(cursor);
      return false;
    }
    final selected = frameId(_selectedFrame), previousPos = _videoPositionUs;
    String id;
    do {
      id = 'frame-${++_frameSerial}';
    } while (_frames.any((f) => f.id == id));
    final frame = _Frame(id)
      ..sourceTimeUs = us
      ..durationUs = durationUs ?? _drawingHoldUs(us, 1, _fps);
    final copies = <_Layer, Map<int, Uint32List>>{};
    final poses = <_Layer, PhotoLayer>{};
    if (duplicate && mediaDrawingActive) {
      for (final l in _layers) {
        if (l.backgroundTiles == null) {
          copies[l] = CelTiles.snapshotOf(l.existingTiles);
          final pose = photoAtFrame(_layers.indexOf(l), _selectedFrame);
          if (pose != null) poses[l] = pose;
        }
      }
    }
    var inserted = false;
    void swap() {
      _frameEndTicks = null;
      if (inserted) {
        selectFrame(_frames.indexWhere((f) => f.id == selected));
        _frames.remove(frame);
        for (final l in _layers) {
          l.cels.remove(id);
          l.photoPoses.remove(id);
        }
        _selectedFrame = _frames.indexWhere((f) => f.id == selected);
        _videoPositionUs = previousPos;
      } else {
        final prior = frameId(_selectedFrame);
        _frames.add(frame);
        _frames.sort(
          (a, b) => (a.sourceTimeUs ?? 0).compareTo(b.sourceTimeUs ?? 0),
        );
        _selectedFrame = _frames.indexWhere((f) => f.id == prior);
        for (final e in copies.entries) {
          e.key.cels[id] = e.value;
        }
        for (final e in poses.entries) {
          e.key.photoPoses[id] = e.value;
        }
        _videoPositionUs = cursor;
      }
      inserted = !inserted;
      _updateDrawingEnd();
      _syncVideoCel();
    }

    swap();
    _remember(Sketch._sharedCelHistoryWeight(copies.values), swap);
    return true;
  }

  bool setMediaDurationTicks(int ticks) {
    if (videoEdit == null || !mediaDrawingActive || ticks < 1 || ticks > 600)
      return false;
    final frame = _frames[_selectedFrame];
    int? next = _drawingHoldUs(frame.sourceTimeUs ?? 0, ticks, _fps);
    if (frame.durationUs == next) return false;
    void swap() {
      final old = frame.durationUs;
      frame.durationUs = next;
      next = old;
      _updateDrawingEnd();
      _syncVideoCel();
    }

    swap();
    _remember(1, swap);
    return true;
  }
}
