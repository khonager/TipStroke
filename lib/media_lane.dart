part of 'timeline_panel.dart';

enum _Lane { drawing, video, sound }

mixin _MediaEditing on State<TimelinePanel> {
  Sketch get doc;
  bool get running;
  int get _currentTick;
  void play();
  void stop();
  Widget _reveal(Widget child);
  void _settleSize(bool open);
  void _seekArtwork(int time);
  void _clearSelection();
  _Lane? _lane;
  _Lane get lane => _lane == _Lane.sound && doc.sounds.isNotEmpty
      ? _Lane.sound
      : doc.videoEdit == null
      ? _Lane.drawing
      : _lane == null || _lane == _Lane.sound
      ? _Lane.video
      : _lane!;
  bool get audio => lane == _Lane.sound;
  final _chosen = <String>{};
  List<TimedClip>? _ordering;
  VideoEdit? _beforeOrder;
  bool _multiple = false, _working = false;
  int? _cursor, _audioTailStart;
  AudioRecorder? _recorder;
  int _recordAt = 0;
  late final _sound = TimelineSound(_error);
  int get _now => doc.videoEdit == null
      ? doc.playbackPosition(_currentTick) * 1000000 ~/ doc.fps
      : doc.videoPositionUs;
  int get _end =>
      doc.videoEdit?.durationUs ?? (doc.totalTicks * 1000000 / doc.fps).ceil();
  List<TimedClip> get _items {
    if (audio) return doc.sounds;
    final video = doc.videoEdit;
    return [
      if (video != null)
        for (final (i, c) in video.clips.indexed)
          TimedClip(
            video.assets[c.assetId]!,
            c,
            video.startUs(i),
            overlay: video.isOverlay(i),
          ),
    ];
  }

  void _error(Object e) {
    if (mounted)
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(
          content: Text(
            e is FormatException ? e.message : 'Could not process media. $e',
          ),
        ),
      );
  }

  void _finishEdit() {
    _chosen.clear();
    _ordering = null;
    _beforeOrder = null;
    _multiple = false;
    _cursor = null;
  }

  String? get selectedVideoId =>
      lane == _Lane.video && _chosen.length == 1 ? _chosen.single : null;

  void showVideoTrack([String? id]) {
    final edit = doc.videoEdit;
    if (edit == null) return;
    if (running) stop();
    _switch(_Lane.video);
    final index = edit.clips.indexWhere((c) => c.id == id);
    if (index < 0) return;
    final start = edit.startUs(index);
    final clip = edit.clips[index];
    setState(() => _chosen.add(clip.id));
    if (_now < start || _now >= start + clip.durationUs) {
      _seekArtwork(start);
      widget.change();
    }
  }

  void _switch(_Lane next) {
    setState(() {
      _finishEdit();
      _clearSelection();
      _lane = next;
    });
    _settleSize(true);
  }

  void _seek(int us) {
    if (running) stop();
    _seekArtwork(us.clamp(0, _end - 1));
    setState(() => _cursor = audio ? us : null);
    _sound.follow(us, scrub: true);
  }

  Widget mediaButton() => PopupMenuButton<String>(
    tooltip: 'Video and audio',
    icon: const Icon(Icons.graphic_eq),
    enabled: !running && !_working,
    onSelected: _command,
    itemBuilder: (_) => [
      const PopupMenuItem(value: 'drawing', child: Text('Drawing frames')),
      if (doc.videoEdit != null)
        const PopupMenuItem(value: 'video', child: Text('Video clips')),
      if (doc.sounds.isNotEmpty)
        const PopupMenuItem(value: 'sound', child: Text('Audio clips')),
      const PopupMenuItem(value: 'record', child: Text('Record audio')),
      const PopupMenuItem(value: 'importSound', child: Text('Import audio')),
      if (widget.editClips != null)
        PopupMenuItem(
          value: 'advanced',
          child: Text(
            doc.videoEdit == null
                ? 'Import photo or video'
                : 'Import and keyframes',
          ),
        ),
      if (doc.videoEdit != null)
        const PopupMenuItem(
          value: 'appendDrawing',
          child: Text('Append drawing after media'),
        ),
    ],
  );
  Future<void>? _recordOperation;
  bool get hasRecording => _recorder != null || _recordOperation != null;
  Future<void> finishRecording() async {
    try {
      await _recordOperation;
    } catch (_) {
      return;
    }
    if (mounted && _recorder != null) await _command('record');
  }

  Future<void> _record() async {
    if (_recorder != null) {
      final recorder = _recorder!;
      setState(() => _recorder = null);
      if (running) stop();
      String? path;
      try {
        path = await recorder.stop();
      } finally {
        await recorder.dispose();
      }
      if (path != null && mounted)
        await _installAudio(File(path), 'Voiceover', _recordAt, recorded: true);
      return;
    }
    final root = doc.videoDirectory;
    if (root == null) throw const FormatException('Save the drawing first.');
    final folder = await Directory('${root.path}/media')
        .create(recursive: true);
    final recorder = AudioRecorder();
    try {
      if (!await recorder.hasPermission())
        throw const FormatException('Allow microphone access to record sound.');
      if (!mounted) return;
      _recordAt = _cursor ?? _now;
      await recorder.start(
        const RecordConfig(encoder: AudioEncoder.aacLc, numChannels: 1),
        path: '${folder.path}/${mediaId()}.m4a',
      );
      if (!mounted) return;
      setState(() => _recorder = recorder);
      _settleSize(true);
      _sound.stop();
      if (_recordAt < _end) play();
    } finally {
      if (_recorder != recorder) await recorder.dispose();
    }
  }

  Future<void> _installAudio(
    File file,
    String name,
    int at, {
    bool recorded = false,
    TimedClip? replace,
  }) async {
    final root = doc.videoDirectory;
    if (root == null) throw const FormatException('Save the drawing first.');
    final duration = await audioDuration(file);
    if (duration == null || duration <= 0 || duration > maxVideoUs - at)
      throw const FormatException(
        'Choose a playable sound with a known duration.',
      );
    final id = mediaId(), title = name.substring(0, math.min(name.length, 120));
    final filename = recorded
        ? file.uri.pathSegments.last
        : '$id.${file.path.split(".").last}';
    final a = VideoAsset(id, title, 'audio', filename, duration);
    final clip = VideoClip(
      replace?.clip.id ?? mediaId(),
      id,
      title,
      0,
      replace == null ? duration : math.min(duration, replace.clip.durationUs),
    );
    if (!recorded) await ImportedClip(file, a, clip, 0, 0).copyInto(root);
    if (!mounted) return;
    final next = TimedClip(a, clip, at);
    if (replace != null && !doc.sounds.contains(replace)) return;
    doc.setSounds([
      for (final s in doc.sounds) s == replace ? next : s,
      if (replace == null) next,
    ]);
    _switch(_Lane.sound);
    _chosen.add(clip.id);
    _cursor = at;
    widget.change();
  }

  Future<void> _command(String action) async {
    if (_working) return;
    final list = _items,
        active = list.where((s) => _chosen.contains(s.clip.id)).toList();
    final s = active.firstOrNull;
    final before = doc.videoEdit;
    final previous = doc.sounds;
    final at = _cursor ?? _now;
    _working = true;
    try {
      for (final l in _Lane.values) {
        if (action == l.name) {
          _switch(l);
          return;
        }
      }
      if (action == 'appendDrawing') {
        if (doc.appendMediaDrawing()) {
          _switch(_Lane.drawing);
          widget.change();
        }
        return;
      }
      if (action == 'order' && s!=null && before!=null && !audio) {
        setState((){
          _beforeOrder=before;
          _ordering=list.where((e)=>e.overlay==s.overlay).toList();
        });
        return;
      }
      if (action == 'advanced') {
        widget.editClips?.call(context);
        return;
      }
      if (action == 'record') {
        try {
          _recordOperation = _record();
          try {
            await _recordOperation;
          } catch (_) {
            return;
          }
        } finally {
          _recordOperation = null;
        }
        return;
      }
      if (action == 'importSound' || action == 'replace' && audio) {
        final f = await FilePicker.pickFile(
          type: FileType.custom,
          allowedExtensions: const [
            'wav',
            'aac',
            'mp3',
            'm4a',
            'ogg',
            'flac',
            'opus',
            'aiff',
          ],
        );
        if (!mounted || f?.path == null) return;
        final replacing = action == 'replace' ? s : null;
        await _installAudio(
          File(f!.path!),
          f.name,
          replacing?.start ?? at,
          replace: replacing,
        );
        return;
      }
      if (s == null) return;
      final c = s.clip, m = c.mix;
      final next = List.of(list);
      final ids = <String>{};
      if (action == 'delete') {
        next.removeWhere((e) => active.contains(e));
      } else if (action == 'duplicate') {
        final offset =
            active.map((s) => s.end).reduce(math.max) -
            active.map((s) => s.start).reduce(math.min);
        final shift = audio
            ? offset
            : math.max(
                offset,
                list.map((e) => e.end).reduce(math.max) -
                    active.map((e) => e.start).reduce(math.min),
              );
        for (final e in active) {
          final id = mediaId();
          ids.add(id);
          next.add(
            TimedClip(
              e.asset,
              e.clip
                  .trim(
                    e.clip.sourceInUs,
                    e.clip.sourceInUs + e.clip.durationUs,
                    newId: id,
                  )
                  .transition(0),
              e.start + shift,
              overlay: e.overlay,
            ),
          );
        }
      } else if (action == 'split') {
        for (final e in active.where((e) => at > e.start && at < e.end)) {
          final old = e.clip,
              cut = old.sourceInUs + at - e.start,
              id = mediaId();
          ids.add(id);
          final index = next.indexOf(e);
          next[index] = TimedClip(
            e.asset,
            old.trim(old.sourceInUs, cut),
            e.start,
            overlay: e.overlay,
          );
          next.insert(
            index + 1,
            TimedClip(
              e.asset,
              old.trim(cut, old.sourceInUs + old.durationUs, newId: id),
              at,
              overlay: e.overlay,
            ),
          );
        }
      } else if (action == 'extract') {
        final root = doc.videoDirectory!;
        final file =
            doc.pendingVideoSources[s.asset.fileName] ??
            File('${root.path}/media/${s.asset.fileName}');
        if (await audioDuration(file) == null)
          throw const FormatException('This clip has no audio.');
        if (!mounted || before != doc.videoEdit || previous != doc.sounds)
          return;
        final sound = TimedClip(
          s.asset,
          c
              .trim(c.sourceInUs, c.sourceInUs + c.durationUs, newId: mediaId())
              .adjusted(s.asset, m.change(muted: false)),
          s.start,
        );
        doc.setSounds(
          [...previous, sound],
          video: before!.replace(
            list.indexOf(s),
            c.adjusted(s.asset, m.change(muted: true)),
          ),
        );
        _switch(_Lane.sound);
        _chosen.add(sound.clip.id);
        widget.change();
        return;
      } else if (action == 'replace') {
        final f = await chooseClip();
        if (f?.path == null || !mounted) return;
        final incoming = await ImportedClip.read(File(f!.path!), f.name);
        await incoming.copyInto(doc.videoDirectory!);
        final a = incoming.asset;
        next[list.indexOf(s)] = TimedClip(
          a,
          VideoClip(
            c.id,
            a.id,
            a.name,
            0,
            math.min(c.durationUs, a.durationUs),
            keys: c.keys,
            abovePaintLayer: c.abovePaintLayer,
            overlayHidden: c.overlayHidden,
          ),
          s.start,
          overlay: s.overlay,
        );
        ids.add(c.id);
      } else {
        final mix = switch (action) {
          'mute' => m.change(muted: !m.muted),
          'reverse' => m.change(reverse: !m.reverse),
          'reset' => const ClipMix(),
          _ => await showDialog<ClipMix>(
            context: context,
            builder: (_) => _MixDialog(m),
          ),
        };
        if (mix == null) return;
        final clip = action == 'reset'
            ? VideoClip(
                c.id,
                c.assetId,
                c.name,
                0,
                s.asset.durationUs,
                abovePaintLayer: c.abovePaintLayer,
              )
            : c.adjusted(s.asset, mix);
        next[list.indexOf(s)] = TimedClip(
          s.asset,
          clip,
          s.start,
          overlay: s.overlay,
        );
        ids.add(c.id);
      }
      if (mounted && before == doc.videoEdit && previous == doc.sounds)
        _commitMedia(next, ids);
    } catch (e) {
      _error(e);
    } finally {
      _working = false;
      if (mounted) setState(() {});
    }
  }

  void _commitMedia(List<TimedClip> next, Set<String> ids, {int? position}) {
    try {
      if (audio) {
        doc.setSounds(next);
      } else {
        doc.setVideoEdit(
          doc.videoEdit!.positioned(next),
          positionUs: position ?? _cursor ?? _now,
        );
      }
      setState(() {
        _chosen
          ..clear()
          ..addAll(ids);
        _multiple = ids.length > 1;
        if (next.isEmpty) _finishEdit();
        if (ids.length == 1 && next.isNotEmpty) {
          final chosen = next.firstWhere((s) => s.clip.id == ids.first);
          if ((_cursor ?? _now) >= chosen.end ||
              (_cursor ?? _now) < chosen.start) {
            _cursor = audio ? chosen.start : null;
            _seekArtwork(chosen.start.clamp(0, _end - 1));
          }
        }
      });
      widget.change();
    } on FormatException catch (e) {
      _error(e);
    }
  }

  Widget _mediaSeekBar(int span, int at) => FineSlider(
    activeColor: canvasAccent,
    sliderKey: const ValueKey('media-time'),
    max: math.max(1, span - 1).toDouble(),
    value: at.clamp(0, span - 1).toDouble(),
    semanticFormatterCallback: (v) =>
        '${(v / 1000000).toStringAsFixed(2)} seconds',
    onChangeStart: (_) {
      if (running) stop();
    },
    onChanged: (v) => _seek(v.round()),
    onChangeEnd: (_) => widget.change(),
  );

  void _endOrder(bool save){
    final order=_ordering!;
    final edit=_beforeOrder;
    setState((){_ordering=null;_beforeOrder=null;});
    if(!save || edit==null || doc.videoEdit!=edit)return;
    final overlay=order.first.overlay;
    final clips=List.of(edit.clips);
    var n=0;
    for(var i=0;i<clips.length;i++){
      if(edit.isOverlay(i)==overlay)clips[i]=order[n++].clip;
    }
    if(clips.indexed.every((e)=>edit.clips[e.$1]==e.$2))return;
    final next=edit.normalized(clips);
    final index=clips.indexWhere((c)=>_chosen.contains(c.id));
    doc.setVideoEdit(next,positionUs:overlay || index<0?doc.videoPositionUs:next.startUs(index));
    widget.change();
  }

  Widget _clipRow(Widget playButton, Widget expandButton, Widget actions) {
    if(_ordering case final order?){
      return Column(mainAxisSize:MainAxisSize.min,children:[
        Row(children:[
          IconButton(tooltip:'Cancel arranging',onPressed:()=>_endOrder(false),icon:const TipIcon(Icons.close)),
          Expanded(child:Text(order.first.overlay?'Arrange overlays':'Arrange clips',textAlign:TextAlign.center)),
          IconButton(tooltip:'Save order',onPressed:()=>_endOrder(true),icon:const TipIcon(Icons.check)),
        ]),
        SizedBox(height:62,child:ReorderableListView.builder(
          scrollDirection:Axis.horizontal,buildDefaultDragHandles:false,
          itemCount:order.length,padding:const EdgeInsets.symmetric(horizontal:6),
          onReorderItem:(from,to)=>setState(()=>order.insert(to,order.removeAt(from))),
          itemBuilder:(_,i){
            final item=order[i];
            return ReorderableDragStartListener(key:ValueKey(item.clip.id),index:i,
              child:Container(key:ValueKey('drag-$i'),width:120,margin:const EdgeInsets.fromLTRB(2,0,2,6),
                clipBehavior:Clip.antiAlias,decoration:BoxDecoration(borderRadius:BorderRadius.circular(9),
                  border:Border.all(width:2,color:_chosen.contains(item.clip.id)?canvasAccent:Colors.white24)),
                child:Stack(fit:StackFit.expand,children:[
                  _Still(doc,item,0),
                  Align(alignment:Alignment.bottomCenter,child:ColoredBox(color:Colors.black54,
                    child:Row(children:[const TipIcon(Icons.drag_indicator,size:17),Expanded(child:Text(item.clip.name,maxLines:1,overflow:TextOverflow.ellipsis))]))),
                ])));
          },
        )),
      ]);
    }
    final list = _items;
    final selected = list.where((e) => _chosen.contains(e.clip.id)).toList();
    final current = selected.firstOrNull;
    final at = _cursor ?? _now;
    final span = list.fold(_end, (v, e) => math.max(v, e.end));
    final canCut = selected.any((s) => s.start < at && s.end > at);
    return LayoutBuilder(
      builder: (context, bounds) {
        final wide =
            bounds.maxWidth >=
            660 * MediaQuery.textScalerOf(context).scale(14) / 14;
        final rail = _mediaSeekBar(span, at);
        Widget button(
          String label,
          IconData icon,
          String action, {
          bool enabled = true,
        }) {
          final tap = running || !enabled ? null : () => _command(action);
          if (!wide &&
              label == 'Split' &&
              bounds.maxWidth >= 332 &&
              MediaQuery.textScalerOf(context).scale(14) <= 17) {
            return TextButton.icon(
              style: TextButton.styleFrom(foregroundColor: Colors.white),
              onPressed: tap,
              icon: Icon(icon, size: 18),
              label: const Text('Split'),
            );
          }
          return wide
              ? TextButton.icon(
                  style: TextButton.styleFrom(foregroundColor: Colors.white),
                  onPressed: tap,
                  icon: Icon(icon, size: 19),
                  label: Text(label),
                )
              : IconButton(
                  tooltip: label,
                  icon: Icon(icon, size: 20),
                  onPressed: tap,
                );
        }

        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              height: 48,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  playButton,
                  if (current == null) ...[
                    mediaButton(),
                    if (doc.videoEdit != null)
                      IconButton(
                        tooltip: 'Add drawing here',
                        icon: const Icon(Icons.add_box_outlined),
                        onPressed: running
                            ? null
                            : () {
                                if (doc.addMediaDrawing()) {
                                  widget.change();
                                  _switch(_Lane.drawing);
                                }
                              },
                      ),
                    if (wide) Expanded(child: rail) else const Spacer(),
                    expandButton,
                    actions,
                  ] else ...[
                    button(
                      'Split',
                      Icons.content_cut,
                      'split',
                      enabled: canCut,
                    ),
                    button(
                      'Duplicate',
                      Icons.control_point_duplicate,
                      'duplicate',
                    ),
                    button('Delete', Icons.delete_outline, 'delete'),
                    if (wide) Expanded(child: rail),
                    if (wide && selected.length == 1)
                      button('Volume', Icons.volume_up_outlined, 'mix'),
                    PopupMenuButton<String>(
                      tooltip: 'Clip options',
                      enabled: !running,
                      icon: const Icon(Icons.more_horiz),
                      onSelected: _command,
                      itemBuilder: (_) => [
                        if (selected.length == 1) ...[
                          const PopupMenuItem(
                            value: 'mix',
                            child: Text('Volume, fades and speed'),
                          ),
                          PopupMenuItem(
                            value: 'mute',
                            child: Text(
                              current.clip.mix.muted ? 'Unmute' : 'Mute',
                            ),
                          ),
                          PopupMenuItem(
                            value: 'reverse',
                            child: Text(
                              current.clip.mix.reverse
                                  ? 'Play forward'
                                  : 'Reverse',
                            ),
                          ),
                          if (!audio && current.asset.kind == 'video')
                            const PopupMenuItem(
                              value: 'extract',
                              child: Text('Extract audio'),
                            ),
                          const PopupMenuItem(
                            value: 'replace',
                            child: Text('Replace source'),
                          ),
                          const PopupMenuItem(
                            value: 'reset',
                            child: Text('Reset edits'),
                          ),
                        ],
                        if (!audio && list.where((s)=>s.overlay==current.overlay).length>1)
                          PopupMenuItem(value:'order',child:Text(current.overlay?'Arrange overlays':'Arrange clips')),
                        if (!audio)
                          const PopupMenuItem(
                            value: 'appendDrawing',
                            child: Text('Append drawing after media'),
                          ),
                        if (!audio &&
                            widget.editClips != null &&
                            selected.length == 1)
                          const PopupMenuItem(
                            value: 'advanced',
                            child: Text('Import and keyframes'),
                          ),
                        const PopupMenuItem(
                          value: 'record',
                          child: Text('Record audio'),
                        ),
                        const PopupMenuItem(
                          value: 'importSound',
                          child: Text('Import audio'),
                        ),
                      ],
                    ),
                    IconButton(
                      tooltip: 'Done',
                      icon: const Icon(Icons.check),
                      onPressed: () {
                        if (running) stop();
                        _switch(_Lane.drawing);
                      },
                    ),
                  ],
                ],
              ),
            ),
            _reveal(
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _ClipLane(
                    key: ValueKey(lane),
                    doc: doc,
                    items: list,
                    audio: audio,
                    at: at,
                    span: span,
                    chosen: _chosen,
                    enabled: !running && !_working,
                    select: (s, multi) {
                      setState(() {
                        final id = s.clip.id;
                        if (multi) _multiple = true;
                        if (!_multiple) _chosen.clear();
                        if (!multi && _multiple && _chosen.contains(id)) {
                          _chosen.remove(id);
                        } else {
                          _chosen.add(id);
                        }
                        if (_chosen.isEmpty) _multiple = false;
                      });
                      if (at < s.start || at >= s.end) _seek(s.start);
                    },
                    preview: widget.preview,
                    commit: (items, position) => _commitMedia(
                      items,
                      Set.of(_chosen),
                      position: position,
                    ),
                  ),
                  if (!wide) SizedBox(height: 32, child: rail),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _MixDialog extends StatefulWidget {
  const _MixDialog(this.mix);
  final ClipMix mix;
  @override
  State<_MixDialog> createState() => _MixState();
}

class _MixState extends State<_MixDialog> {
  late ClipMix mix = widget.mix;
  @override
  Widget build(BuildContext context) {
    Widget slider(
      String label,
      double v,
      double min,
      double max,
      void Function(double) change,
    ) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label),
        Slider(
          value: v,
          min: min,
          max: max,
          divisions: ((max - min) * 20).round(),
          onChanged: (n) => setState(() => change(n)),
        ),
      ],
    );
    return AlertDialog(
      title: const Text('Clip settings'),
      scrollable: true,
      content: SizedBox(
        width: 320,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            slider(
              'Volume  ${(mix.volume * 100).round()}%',
              mix.volume,
              0,
              2,
              (v) => mix = mix.change(volume: v, muted: false),
            ),
            slider(
              'Fade in  ${mix.fadeIn.toStringAsFixed(2)} s',
              mix.fadeIn,
              0,
              5,
              (v) => mix = mix.change(fadeIn: v),
            ),
            slider(
              'Fade out  ${mix.fadeOut.toStringAsFixed(2)} s',
              mix.fadeOut,
              0,
              5,
              (v) => mix = mix.change(fadeOut: v),
            ),
            slider(
              'Speed  ${mix.speed.toStringAsFixed(2)}×',
              mix.speed,
              .5,
              2,
              (v) => mix = mix.change(speed: v),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, mix),
          child: const Text('Apply'),
        ),
      ],
    );
  }
}

class _ClipLane extends StatefulWidget {
  const _ClipLane({
    super.key,
    required this.doc,
    required this.items,
    required this.audio,
    required this.at,
    required this.span,
    required this.chosen,
    required this.enabled,
    required this.select,
    required this.commit,
    required this.preview,
  });
  final Sketch doc;
  final List<TimedClip> items;
  final bool audio, enabled;
  final int at, span;
  final Set<String> chosen;
  final void Function(TimedClip, bool) select;
  final void Function(List<TimedClip>, int?) commit;
  final VoidCallback preview;
  @override
  State<_ClipLane> createState() => _LaneState();
}

class _LaneState extends State<_ClipLane> {
  double zoom = 1, scroll = 0, startZoom = 1, anchor = 0;
  List<TimedClip>? draft;
  double drag = 0;
  int? origin;
  final peaks = <String, Future<Uint8List>>{};
  Timer? pause;
  double startY = 0;
  double? fineStart;
  int fineBase = 0, lastShift = 0;
  int? previewTime;
  VideoEdit? source;

  void clearDrag(Sketch doc) {
    pause?.cancel();
    if (source != null) doc.clipDraft = null;
    source = null;
    previewTime = null;
    fineStart = null;
    lastShift = 0;
    draft = null;
    origin = null;
  }

  @override
  void didUpdateWidget(_ClipLane old) {
    super.didUpdateWidget(old);
    if (old.doc != widget.doc ||
        old.span != widget.span ||
        !widget.enabled ||
        source != null && source != widget.doc.videoEdit) {
      clearDrag(old.doc);
    }
  }

  @override
  void dispose() {
    clearDrag(widget.doc);
    super.dispose();
  }

  void begin(TimedClip clip, double y) {
    origin = clip.start;
    startY = y;
    drag = 0;
    if (!widget.audio) source = widget.doc.videoEdit;
  }

  void finish({bool cancel = false}) {
    if (origin == null) return;
    final items = draft;
    final at = previewTime;
    setState(() => clearDrag(widget.doc));
    if (!cancel && items != null && drag.abs() >= 1) {
      widget.commit(items, at);
    } else if (at != null) {
      widget.preview();
    }
  }

  // A pause during a video drag switches to ten pixels per source frame.
  // GIFs use their own variable frame boundaries.
  int offsetFor(TimedClip s, int side, double scale) {
    final us = (drag / scale).round();
    if (widget.audio) return us;
    if (fineStart == null) {
      pause?.cancel();
      pause = Timer(const Duration(milliseconds: 450), () {
        fineStart = drag;
        fineBase = lastShift;
      });
    }
    final base = side == 0
        ? s.start
        : s.clip.sourceInUs + (side < 0 ? 0 : s.clip.durationUs);
    final value = base + (fineStart == null ? us : fineBase);
    final steps = fineStart == null ? 0 : ((drag - fineStart!) / 10).round();
    final boundary = side == 0 ? null : s.asset.gifBoundary(value, steps);
    final fps = side == 0
        ? widget.doc.fps
        : s.asset.frameRate ?? widget.doc.fps;
    return (boundary ??
            (((value * fps / 1e6).round() + steps) * 1e6 / fps).round()) -
        base;
  }

  void update(TimedClip s, int side, double dx, double scale) {
    if (!widget.enabled || origin == null) return;
    drag += dx;
    final us = offsetFor(s, side, scale);
    final list = widget.items;
    final next = List.of(list);
    final index = list.indexWhere((e) => e.clip.id == s.clip.id);
    if (index < 0) return;
    try {
      if (side == 0) {
        final selected = list.where((e) => widget.chosen.contains(e.clip.id));
        if (selected.isEmpty) return;
        final shift = us.clamp(
          -selected.map((e) => e.start).reduce(math.min),
          maxVideoUs - selected.map((e) => e.end).reduce(math.max),
        );
        for (final e in selected) {
          next[list.indexOf(e)] = TimedClip(
            e.asset,
            e.clip,
            e.start + shift,
            overlay: e.overlay,
          );
        }
      } else {
        final item = list[index], c = item.clip;
        final min = math.min(
          c.durationUs,
          widget.audio
              ? 10000
              : (1000000 / (s.asset.frameRate ?? widget.doc.fps)).round(),
        );
        final maxEnd = c.limit(item.asset) - c.sourceInUs - c.durationUs;
        final left = side < 0
            ? us.clamp(-math.min(item.start, c.sourceInUs), c.durationUs - min)
            : 0;
        final right = side > 0
            ? us.clamp(min - c.durationUs, math.max(0, maxEnd))
            : 0;
        next[index] = TimedClip(
          item.asset,
          c.trim(
            c.sourceInUs + left,
            c.sourceInUs + c.durationUs + right.toInt(),
          ),
          item.start + left,
          overlay: item.overlay,
        );
      }
      if (source case final original?) {
        final edit = original.positioned(next);
        if (edit == null) return;
        final point = side > 0 ? next[index].end - 1 : next[index].start;
        lastShift = side > 0
            ? next[index].end - s.end
            : next[index].start - s.start;
        previewTime = point;
        widget.doc.clipDraft = (edit: edit, us: point);
        widget.preview();
      }
      setState(() => draft = next);
    } on FormatException {
      // Retain the last valid preview when a move would overwrite another clip.
      return;
    }
  }

  Future<void> choose(List<TimedClip> group) async {
    final result = await showModalBottomSheet<TimedClip>(
      context: context,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final e in group)
              ListTile(
                leading: Icon(
                  widget.audio ? Icons.graphic_eq : Icons.movie_outlined,
                ),
                title: Text(e.clip.name),
                subtitle: Text(
                  '${(e.start / 1e6).toStringAsFixed(2)} – ${(e.end / 1e6).toStringAsFixed(2)} s',
                ),
                selected: widget.chosen.contains(e.clip.id),
                onTap: () => Navigator.pop(ctx, e),
              ),
          ],
        ),
      ),
    );
    if (mounted && result != null) widget.select(result, false);
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 58,
    child: LayoutBuilder(
      builder: (_, bounds) {
        final width = bounds.maxWidth;
        scroll = scroll.clamp(0, width * (zoom - 1));
        final scale = width * zoom / widget.span;
        if (!widget.enabled && zoom > 1) {
          final pos = widget.at * scale - scroll;
          if (pos < 0 || pos > width)
            scroll = (widget.at * scale - width / 2).clamp(
              0,
              width * (zoom - 1),
            );
        }
        final tint = widget.audio
            ? const Color(0xffc7adff)
            : const Color(0xff7ee8b7);
        final list = draft ?? widget.items;
        final selected = widget.chosen;
        final ordered = [
          ...list.where((s) => !selected.contains(s.clip.id)),
          ...list.where((s) => selected.contains(s.clip.id)),
        ];
        final root = widget.doc.videoDirectory;
        double x(int us) => us * scale - scroll;
        Widget tile(TimedClip s) {
          final active = selected.contains(s.clip.id);
          final w = math.max(2.0, s.clip.durationUs * scale - 2);
          final visibleLeft = x(s.start).clamp(0.0, width - 1);
          final visibleRight = math.min(width, x(s.start) + w);
          final left = math.max(0.0, visibleLeft - x(s.start));
          final shown = math.max(1.0, visibleRight - visibleLeft);
          final grip = math.min(32.0, shown / 3);
          Widget handle(int side) => Positioned(
            top: 0,
            bottom: 0,
            width: grip,
            left: side < 0 ? 0 : null,
            right: side > 0 ? 0 : null,
            child: GestureDetector(
              key: ValueKey('clip-${side < 0 ? "start" : "end"}-${s.clip.id}'),
              behavior: HitTestBehavior.opaque,
              dragStartBehavior: DragStartBehavior.down,
              onHorizontalDragStart: (d) => begin(s, d.globalPosition.dy),
              onHorizontalDragUpdate: (d) => update(
                s,
                side,
                d.delta.dx * sliderSpeed((d.globalPosition.dy - startY).abs()),
                scale,
              ),
              onHorizontalDragEnd: (_) => finish(),
              onHorizontalDragCancel: () => finish(cancel: true),
              child: Align(
                alignment: side < 0
                    ? Alignment.centerLeft
                    : Alignment.centerRight,
                child: Container(
                  width: 14,
                  color: tint,
                  child: const Center(
                    child: FittedBox(
                      child: Icon(
                        Icons.drag_indicator,
                        color: Colors.black,
                        size: 15,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
          final file =
              widget.doc.pendingVideoSources[s.asset.fileName] ??
              File('${root?.path}/media/${s.asset.fileName}');
          return Positioned(
            key: ValueKey('media-${s.clip.id}'),
            left: visibleLeft,
            width: shown,
            top: 5,
            bottom: 3,
            child: GestureDetector(
              key: ValueKey('clip-move-${s.clip.id}'),
              onTap: () => widget.select(s, false),
              dragStartBehavior: DragStartBehavior.down,
              onHorizontalDragStart: active && !widget.audio
                  ? (d) => begin(s, d.globalPosition.dy)
                  : null,
              onHorizontalDragUpdate: active && !widget.audio
                  ? (d) => update(
                      s,
                      0,
                      d.delta.dx *
                          sliderSpeed((d.globalPosition.dy - startY).abs()),
                      scale,
                    )
                  : null,
              onHorizontalDragEnd: active && !widget.audio
                  ? (_) => finish()
                  : null,
              onHorizontalDragCancel: () => finish(cancel: true),
              onLongPressStart: (d) {
                widget.select(s, true);
                begin(s, d.globalPosition.dy);
              },
              onLongPressMoveUpdate: (d) {
                drag = 0;
                update(s, 0, d.offsetFromOrigin.dx, scale);
              },
              onLongPressEnd: (_) => finish(),
              onLongPressCancel: () => finish(cancel: true),
              child: Container(
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(8),
                  color: Color.alphaBlend(
                    tint.withValues(alpha: .21),
                    const Color(0xff222228),
                  ),
                  border: Border.all(
                    width: active ? 2 : 1,
                    color: active ? tint : Colors.white24,
                  ),
                ),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (root == null)
                      Center(
                        child: Text(
                          s.clip.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      )
                    else if (widget.audio)
                      FutureBuilder<Uint8List>(
                        future: peaks.putIfAbsent(
                          file.path,
                          () => waveform(file, s.asset.durationUs),
                        ),
                        builder: (_, snap) => snap.hasData
                            ? CustomPaint(
                                painter: _Peaks(
                                  s,
                                  snap.data!,
                                  tint,
                                  left,
                                  scale,
                                ),
                              )
                            : Center(
                                child: Text(
                                  s.clip.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                      )
                    else
                      for (
                        int i = left ~/ 64;
                        i < ((left + shown) / 64).ceil();
                        i++
                      )
                        Positioned(
                          left: i * 64 - left,
                          width: 64,
                          top: 0,
                          bottom: 0,
                          child: _Still(
                            widget.doc,
                            s,
                            math.min(
                              s.clip.durationUs - 1,
                              (i * 64 / scale).round(),
                            ),
                          ),
                        ),
                    if (s.clip.mix.muted)
                      const Center(
                        child: Icon(
                          Icons.volume_off,
                          size: 18,
                          shadows: [Shadow(blurRadius: 5)],
                        ),
                      ),
                    if (active && left == 0) handle(-1),
                    if (active && x(s.start) + w <= width + .01) handle(1),
                  ],
                ),
              ),
            ),
          );
        }

        final video = widget.doc.videoEdit;
        final secondary = <({int start, int duration})>[
          if (widget.audio && video != null)
            for (final (i, c) in video.clips.indexed)
              (start: video.startUs(i), duration: c.durationUs),
          if (!widget.audio)
            for (final s in widget.doc.sounds)
              (start: s.start, duration: s.clip.durationUs),
        ];
        final overlaps = list
            .where((s) => s.start <= widget.at && s.end > widget.at)
            .toList();
        return IgnorePointer(
          ignoring: !widget.enabled,
          child: Listener(
            onPointerCancel: (_) => finish(cancel: true),
            child: RawGestureDetector(
              gestures: {
                _TimelinePinch:
                    GestureRecognizerFactoryWithHandlers<_TimelinePinch>(
                      _TimelinePinch.new,
                      (pinch) => pinch
                        ..start = (center) {
                          startZoom = zoom;
                          anchor = (scroll + center) / zoom;
                        }
                        ..update = (center, factor) => setState(() {
                          zoom = (startZoom * factor).clamp(1, 100);
                          scroll = (anchor * zoom - center).clamp(
                            0,
                            width * (zoom - 1),
                          );
                        }),
                    ),
              },
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onHorizontalDragUpdate: (d) => setState(
                  () => scroll = (scroll - d.delta.dx).clamp(
                    0,
                    width * (zoom - 1),
                  ),
                ),
                child: Stack(
                  children: [
                    for (final s in secondary)
                      Positioned(
                        left: x(s.start),
                        width: s.duration * scale,
                        top: 0,
                        height: 3,
                        child: ColoredBox(
                          color: widget.audio
                              ? const Color(0xff7ee8b7)
                              : const Color(0xffc7adff),
                        ),
                      ),
                    for (final s in ordered)
                      if (x(s.end) > 0 && x(s.start) < width ||
                          origin != null && selected.contains(s.clip.id))
                        tile(s),
                    Positioned(
                      top: 0,
                      bottom: 0,
                      left: x(widget.at) - 1,
                      width: 2,
                      child: const IgnorePointer(
                        child: ColoredBox(color: canvasAccent),
                      ),
                    ),
                    if (overlaps.length > 1)
                      Positioned(
                        right: 16,
                        top: 5,
                        child: IconButton(
                          tooltip: 'Overlapping clips',
                          onPressed: () => choose(overlaps),
                          icon: CircleAvatar(
                            radius: 13,
                            backgroundColor: Colors.black87,
                            child: Text(
                              '${overlaps.length}',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 13,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    ),
  );
}

class _Still extends StatefulWidget {
  const _Still(this.doc, this.item, this.us);
  final Sketch doc;
  final TimedClip item;
  final int us;
  @override
  State<_Still> createState() => _StillState();
}

class _StillState extends State<_Still> {
  ui.Image? image;
  int? requested;
  bool loading = false;
  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void didUpdateWidget(_Still old) {
    super.didUpdateWidget(old);
    if (old.item.asset != widget.item.asset) requested = null;
    load();
  }

  Future<void> load() async {
    final e = widget.item;
    final time = e.clip.sourceAt(e.asset, widget.us);
    if (loading || requested == time) return;
    loading = true;
    requested = time;
    try {
      final frame = await clipSourceFrame(
        widget.doc,
        widget.doc.videoDirectory!,
        e.clip,
        e.asset,
        widget.us,
        128,
      );
      if (!mounted) {
        frame.dispose();
        return;
      }
      image?.dispose();
      setState(() => image = frame);
    } catch (_) {
      /* A missing thumbnail must not block editing. */
    } finally {
      loading = false;
      if (mounted) load();
    }
  }

  @override
  void dispose() {
    image?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => image == null
      ? const Icon(Icons.movie_outlined, size: 16)
      : RawImage(image: image, fit: BoxFit.cover);
}

class _Peaks extends CustomPainter {
  _Peaks(this.s, this.peaks, this.color, this.left, this.scale);
  final TimedClip s;
  final Uint8List peaks;
  final Color color;
  final double left, scale;
  @override
  void paint(Canvas canvas, Size size) {
    if (peaks.isEmpty) return;
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.5;
    for (double x = 0; x < size.width; x += 2) {
      final us = s.clip.sourceAt(s.asset, ((x + left) / scale).round());
      final h = math.max(
        1.0,
        peaks[us * peaks.length ~/ s.asset.durationUs] * size.height / 540,
      );
      canvas.drawLine(
        Offset(x, size.height / 2 - h),
        Offset(x, size.height / 2 + h),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_Peaks old) =>
      old.s != s ||
      old.peaks != peaks ||
      old.left != left ||
      old.scale != scale;
}

class _SoundMarks extends StatelessWidget {
  const _SoundMarks(this.sounds, this.end);
  final List<TimedClip> sounds;
  final int end;
  @override
  Widget build(BuildContext context) => SizedBox(
    height: 3,
    child: LayoutBuilder(
      builder: (_, bounds) => Stack(
        children: [
          for (final s in sounds)
            if (s.start < end)
              Positioned(
                left: s.start / end * bounds.maxWidth,
                width:
                    math.min(s.clip.durationUs, end - s.start) /
                    end *
                    bounds.maxWidth,
                top: 0,
                bottom: 0,
                child: ColoredBox(
                  color: s.clip.mix.muted
                      ? Colors.white24
                      : const Color(0xaac7adff),
                ),
              ),
        ],
      ),
    ),
  );
}
