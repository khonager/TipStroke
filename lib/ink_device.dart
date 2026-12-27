part of 'main.dart';

// Every trial mounts a real, private editor paper. It has no project store,
// gallery callbacks, camera persistence, recording or drawing-time tracker.
class _InkDevicePage extends StatefulWidget {
  const _InkDevicePage(this.action, this.store, this.shelf, this.active);
  final InkTestAction action;
  final InkReportStore store;
  final List<LibraryBrush> shelf;
  final LibraryBrush? active;
  @override
  State<_InkDevicePage> createState() => _InkDeviceState();
}

class _InkDeviceState extends State<_InkDevicePage>
    with WidgetsBindingObserver {
  final _playback = ClipPlayback();
  final _zoom = ValueNotifier(100);
  final _tilt = ValueNotifier<int?>(null);
  final _value = ValueNotifier<String?>(null);
  final _name = ValueNotifier<String?>(null);
  final _gestures = GestureOptions();
  final _picture = GlobalKey();
  var _key = GlobalKey<_PaperState>();
  final _rows = <InkRow>[];
  final _frames = InkFrameLog();
  final _overall = Stopwatch();
  final _started = DateTime.now().toUtc().toIso8601String();
  InkCase? _case;
  InkTestSketch? _doc;
  late CanvasMeasurements _measurements;
  InkRow? _report;
  InkRow _device = {};
  String? _stop, _error, _receipt, _exportError;
  bool _downloaded = false;
  bool get _android => defaultTargetPlatform == TargetPlatform.android;
  bool _busy = true, _exporting = false, _saved = false;
  bool _timing = false;
  int _total = 0;
  int? _thermal;
  bool get _paired => showInkExperiments && widget.action == InkTestAction.paired;
  bool get _masks => showInkExperiments && widget.action == InkTestAction.masks;
  bool get _leaseBench => showInkExperiments && widget.action == InkTestAction.lease;
  int? _layerBytes;
  bool get _timeline => _leaseBench || _masks || showInkExperiments && widget.action == InkTestAction.timeline;
  final _markers = <String, List<int>>{};

  Future<void> _marker(String name) async {
    if (!_timeline || defaultTargetPlatform != TargetPlatform.android) return;
    final before = dev.Timeline.now;
    try {
      final emitted = await tipTestHost?.invokeMethod<bool>(name)
          .timeout(const Duration(milliseconds: 300));
      if (emitted == true) _markers[name] = [before, dev.Timeline.now];
    } catch (_) {
      // Optional platform markers never gate the benchmark.
    }
  }

  bool get _phased => _timeline || _paired || widget.action == InkTestAction.phases;
  String get _suite => _leaseBench ? "4K lease comparison" : _masks ? "Mask comparison" : _paired ? 'Worker comparison' : _phased
      ? 'Eight strokes'
      : _long
      ? 'Stress'
      : 'Quick';
  bool get _long => widget.action == InkTestAction.stress;
  bool get _running => mounted && _stop == null;
  int get _limit => _leaseBench ? 30000 : _phased
      ? 6000
      : _long
      ? 3600
      : 1800;
  int get _suiteLimit => _leaseBench ? 150 : _phased
      ? 120
      : _long
      ? 180
      : 45;
  WidgetsBinding get _binding => WidgetsBinding.instance;

  @override
  void initState() {
    super.initState();
    _binding.addObserver(this);
    _binding.addPostFrameCallback((_) {
      if (mounted) _start();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) _cancel('Interrupted');
  }

  @override
  void didHaveMemoryPressure() => _cancel('Memory pressure');
  @override
  void didChangeMetrics() {
    if (_doc != null) _cancel('Window changed');
  }

  void _drop() {
    _key.currentState?._processing.discardFollowing();
    _key.currentState?._processing.clear();
    if (_doc?.wetStroke == true) _doc!.cancel();
  }

  void _cancel(String reason) {
    if (!_busy || !_running || widget.action == InkTestAction.latest) return;
    _stop = reason;
    _drop();
    // The engine may stop delivering frames when the app is suspended.
    // Checkpoint synchronously into the store queue before waiting again.
    if (_total > 0 && _rows.isNotEmpty) unawaited(_publish(reason));
    if (mounted) setState(() {});
  }

  void _stopTiming() {
    if (!_timing) return;
    _timing = false;
    _binding.removeTimingsCallback(_frames.receive);
    _overall.stop();
  }

  @override
  void dispose() {
    _stopTiming();
    _binding.removeObserver(this);
    _drop();
    _playback.dispose();
    _zoom.dispose();
    _tilt.dispose();
    _name.dispose();
    _value.dispose();
    super.dispose();
  }

  Future<int?> _heat() async {
    try {
      return await tipTestHost
          ?.invokeMethod<int>('thermal')
          .timeout(const Duration(milliseconds: 500));
    } catch (_) {
      return null;
    }
  }

  InkRow _snapshot(String status) {
    final summary = inkSummary(_rows, status, _total);
    return {
      'version': 1,
      if (_timeline) ...{
        'timelineVersion': 1,
        'markerWindowsUs': _markers,
        'timelineMethod': 'Relative microseconds from each trial start. Add originUs for Dart monotonic time. Spans are alternating start and duration. Frame timings are [frame, build duration, raster duration] matched by ID. Worker stamps cover completed jobs. GC, GPU upload completion and physical presentation unavailable.',
      },
      if (_leaseBench || _masks) 'comparison': _leaseBench ? 'lease-abba-4k-v1' : 'mask-word-abba-baab-v1',
      if (_paired) 'comparison': 'early-worker-abba-v1',
      'suite': _leaseBench ? 'lease4k' : _phased
          ? 'phases'
          : _long
          ? 'stress'
          : 'quick',
      'startedUtc': _started,
      'device': _device,
      'status': status,
      'planned': _total,
      'elapsedMs': _overall.elapsedMilliseconds,
      'trialBudgetMs': _limit,
      'sustainedBudgetMs': InkTrialBudget(_limit, _leaseBench ? 4 : 8).maxMs,
      'suiteBudgetSeconds': _suiteLimit,
      'thermalAtStop': _thermal,
      'interactionVersion': 1,
      if (_phased) 'projectIO': 'Inactive. Scratch paper has no autosave, recording or project export. Report I/O runs outside trials.',
      'method': _leaseBench ? '4K scratch, Standard reference then Viewport / expanded / expanded / Viewport. Four contacts of 30 samples, five per Flutter frame. Platform layer estimate is not free heap. Sampled Flutter frames, no physical display timing.' : _phased
          ? 'Eight stylus contacts at 1x fit. Each has one down, 29 moves and a lift, 16 ms between synthetic events. Five samples per Flutter frame, lift at packet end. All row times in microseconds from first down except idle from warmup start. Lift is the last lift. Frame counters are cumulative. Peak gap is between sampled callbacks. Image ready means an image handle is available. Worker timing ends before finish. Packet times cover Dart send or receipt only. Nested and asynchronous intervals overlap. No physical display timing or Android event delivery is inferred.'
          : 'Flutter editor stylus handlers. Input time fixed at 120 Hz. Two events per frame or one 9-event burst. Time in microseconds. Engine time is elapsed wall time inside synchronous Sketch calls, including interruptions. Texture submission covers tile conversion and decode request only, excluding asynchronous completion and display. First visible records the first post-frame sample with an RGBA change over 3. FrameTiming covers matched IDs only. Neither measures physical presentation. Readbacks add overhead. Tile hash uses 128 px tiles in row order, native ARGB32 bytes including zeros. Drain gaps start at lift and include the first callback following commit. A separate burst repeats with immediate lift, reverse pen down/move/up and a 7 by 5 logical pixel middle-button pan in one packet. Follow-up dispatch measures synchronous editor handlers. A separate 96 px wet dual check queues eight contacts before the next frame. Its lift interval starts with the first lift. For this check only, each commit renews the trial timeout up to the sustained budget. Queue-full counters count rejected downs even if the banner is already visible. engineUs excludes off-thread raster, reported separately with geometry, transfer and apply under orderedWorker. Worker turnaround ends before the ordinary finish and upload.',
      ...summary,
      'summary':
          '${_device["device"]} · ${_device["buildMode"]} · $_suite\n${summary["summary"]}',
      'rows': [
        for (final row in _rows)
          {
            ...row,
            ..._frames.metrics(row),
            if (row['interaction'] case final InkRow probe)
              'interaction': {...probe, ..._frames.metrics(probe)},
            if (row['sustained'] case final InkRow burst)
              'sustained': {...burst, ..._frames.metrics(burst)},
          },
      ],
    };
  }

  Future<void> _publish(String status) async {
    final io = _phased
        ? (dev.TimelineTask()..start('TipStroke/reportSave'))
        : null;
    final data = _snapshot(status);
    _report = data;
    try {
      await widget.store.save(data);
      _saved = true;
    } catch (_) {
      _saved = false;
    } finally {
      io?.finish();
    }
  }

  Future<void> _start() async {
    try {
      if (widget.action == InkTestAction.latest) {
        _report = await widget.store.load();
        _saved = true;
        return;
      }
      if (tipTest.value?.active == true) {
        _error = 'Finish the running tip test before comparing modes.';
        return;
      }
      final transition = ModalRoute.of(context)?.animation;
      while (_running && transition?.status == AnimationStatus.forward) {
        await _binding.endOfFrame;
      }
      if (!_running) return;
      _device = await inkDevice(context);
      if (!_running) return;
      if (_leaseBench) {
        _layerBytes = await CanvasPresets.layerMemoryAllowance()
            .timeout(const Duration(seconds: 2), onTimeout: () => null);
        if (!_running) return;
        if ((_layerBytes ?? 0) < 32 * 1024 * 1024) {
          _error = '4K test skipped. The device layer budget is below 32 MiB or unavailable.';
          return;
        }
      }
      var jobs = _leaseBench ? [expandedLeaseTrialCase(widget.shelf)] : _masks ? [maskTrialCase(widget.shelf)] : _phased
          ? inkPhaseCases(widget.shelf)
          : inkCases(widget.shelf, stress: _long, active: widget.active);
      if (_paired) {
        jobs = jobs.where((j) => j.id == 'installed-wet' || j.id == 'native-oil').toList();
        if (jobs.length != 1) throw StateError('Missing wet trial');
      }
      _total = jobs.length * (_leaseBench ? 5 : _masks ? 9 : _paired ? 5 : _phased ? 2 : InkMode.values.length);
      _binding.addTimingsCallback(_frames.receive);
      _timing = true;
      if (_timeline) await _marker('inkTraceStart');
      _overall.start();
      for (final (index, job) in jobs.indexed) {
        if (!_running) break;
        final reference = InkReference();
        final consecutive = InkReference();
        final recipe = inkRecipeHash(job);
        // Standard is the reference. Rotate the remaining modes across cases.
        final others = InkMode.values.skip(1).toList();
        for (final (slot, mode) in [
          InkMode.baseline,
          if (_phased)
            InkMode.viewport
          else
            for (int i = 0; i < others.length; i++)
              others[(index + i) % others.length],
          if (_leaseBench || _masks) ...List.filled(_leaseBench ? 3 : 7, InkMode.viewport),
          if (_paired) ...List.filled(3, InkMode.viewport),
        ].indexed) {
          if (!_running) break;
          final batch = (_leaseBench || _masks) && const [2, 3, 5, 8].contains(slot);
          final early = _paired && (slot == 2 || slot == 3);
          if (_overall.elapsed.inSeconds >= _suiteLimit) {
            _stop = 'Time limit';
            break;
          }
          _thermal = await _heat();
          if (!_running) break;
          if ((_thermal ?? 0) >= 3) {
            _stop = 'Device too warm';
            break;
          }
          final row = <String, dynamic>{
            'case': job.id,
            'canvas': [job.width, job.height],
            'brush': _phased ? phaseLabel(job.id) : job.brush.name,
            'recipeSha256': recipe,
            'size': job.size,
            'seed': job.seed,
            'color': job.color,
            'zoom': job.zoom,
            'rotation': job.rotation,
            'mode': batch ? (_leaseBench ? 'expandedLease' : 'maskBatch') : early ? 'earlyWorker' : mode.name,
            if (_leaseBench || _masks) ...{
              'trialIndex': slot,
              'pair': (slot + 1) ~/ 2,
              'usesFallbackBrush': job.id == 'trial-dual' || job.id == '4k-trial-dual',
            },
            if (_paired) ...{
              'pair': (slot + 1) ~/ 2,
              'trialIndex': slot,
              'usesFallbackBrush': job.id == 'native-oil',
            },
            'thermal': _thermal,
            'wet': job.brush.dynamics?.wetPaint == true,
            'dual': job.brush.secondary != null,
            'points': job.points.length,
            'eventsPerFrame': job.packet,
            if (!_phased && mode == InkMode.baseline)
              'path': [
                for (final p in job.points)
                  [
                    p.micros,
                    p.point.dx,
                    p.point.dy,
                    p.pressure,
                    p.tilt,
                    p.direction,
                  ],
              ],
          };

          try {
            await _measure(
              job,
              mode,
              reference,
              row,
              contacts: _leaseBench ? 4 : _phased ? 8 : 1,
            );
            final burst =
                job.id == 'dual-96' &&
                (mode == InkMode.viewport || mode == InkMode.baseline);
            if (_running &&
                (job.id == 'burst-65536' || burst) &&
                row['status'] == 'ok' &&
                _overall.elapsed.inSeconds < _suiteLimit) {
              _drop();
              _thermal = await _heat();
              if (_running && (_thermal ?? 0) < 3) {
                final probe = <String, dynamic>{'mode': mode.name};
                row[burst ? 'sustained' : 'interaction'] = probe;
                try {
                  await _measure(
                    job,
                    mode,
                    consecutive,
                    probe,
                    contacts: burst ? 8 : 2,
                  );
                } catch (error) {
                  probe['status'] = 'error';
                  probe['error'] = error.runtimeType.toString();
                }
              }
            }
          } catch (error) {
            row['status'] = 'error';
            row['error'] = error.runtimeType.toString();
          } finally {
            _drop();
          }
          if (!_running) break;
          _rows.add(row);
          if (_leaseBench && (row['phaseComplete'] != true ||
              row['sameInput'] != true || row['differentPixels'] != 0)) {
            _stop = '4K trial incomplete';
            break;
          }
          if ((_thermal ?? 0) >= 2 ||
              row['status'] == 'timeout' ||
              row['interaction']?['status'] == 'timeout' ||
              row['sustained']?['status'] == 'timeout') {
            await Future<void>.delayed(const Duration(milliseconds: 500));
          }
        }
        if (!_running) break;
        await _publish('Interrupted');
        if (index + 1 < jobs.length) {
          await Future<void>.delayed(Duration(milliseconds: _long ? 500 : 130));
        }
      }
      // Release engines can batch timing callbacks for about a second.
      // Never include this wait in measured drain or stroke times.
      if (_running && _rows.isNotEmpty && kReleaseMode) {
        await Future<void>.delayed(const Duration(milliseconds: 1050));
      }
      _overall.stop();
      if (_timeline) await _marker('inkTraceEnd');
      if (mounted && (_rows.isNotEmpty || _stop == null))
        await _publish(_stop ?? 'Complete');
      if (_rows.isEmpty && _stop != null)
        _error = '$_stop. No trials completed.';
    } catch (e) {
      _error = 'Could not finish the test (${e.runtimeType}).';
    } finally {
      _stopTiming();
      _drop();
      if (mounted)
        setState(() {
          _busy = false;
          _doc = null;
        });
    }
  }

  // Only the test paper enters the readback. It contains no project pixels.
  Future<InkReadback?> _capture() async {
    if (!_running) return null;
    final box =
        _picture.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (box == null || !box.attached || box.size.isEmpty) return null;
    ui.Image? image;
    try {
      image = await box.toImage(pixelRatio: 96 / box.size.width);
      final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      if (data == null) return null;
      return InkReadback(
        Uint8List.sublistView(data),
        image.width,
        image.height,
      );
    } catch (_) {
      return null;
    } finally {
      image?.dispose();
    }
  }

  int _rss() {
    try {
      return ProcessInfo.currentRss;
    } catch (_) {
      return 0;
    }
  }

  // A separate scratch paper keeps the original one-stroke measurements
  // comparable. Issue the follow-up pen packet and camera gesture before
  // yielding a frame, even on hosts fast enough to drain in a single slice.
  void _interact(
    _PaperState paper,
    InkTestSketch doc,
    InkRow row,
    List<RevealPoint> list,
    Offset Function(RevealPoint) pos,
    Duration Function(int) at,
    InkTrialBudget budget,
  ) {
    final contacts = budget.contacts;
    final clock = doc.elapsed;
    final start = clock.elapsedMicroseconds;
    final first = list.last, next = list.first;
    final a = pos(first), b = pos(next);
    final t = list.last.micros + 16666;
    row['pendingAtDown'] = doc.wetStroke;
    paper.down(
      PointerDownEvent(
        pointer: 2,
        kind: PointerDeviceKind.stylus,
        buttons: kStylusContact,
        position: a,
        pressure: first.pressure,
        tilt: first.tilt,
        orientation: first.direction,
        timeStamp: at(t),
      ),
    );
    row['nextDownUs'] = clock.elapsedMicroseconds - start;
    row['nextAccepted'] = paper.active == 2;
    row['buffered'] = paper.queuedPenSamples > 0;
    paper.drag(
      PointerMoveEvent(
        pointer: 2,
        kind: PointerDeviceKind.stylus,
        buttons: kStylusContact,
        position: b,
        delta: b - a,
        pressure: next.pressure,
        tilt: next.tilt,
        orientation: next.direction,
        timeStamp: at(t + 8333),
      ),
    );
    paper.end(
      PointerUpEvent(
        pointer: 2,
        kind: PointerDeviceKind.stylus,
        position: b,
        timeStamp: at(t + 16666),
      ),
    );
    int accepted = row['nextAccepted'] == true ? 2 : 1;
    int attempted = 2;
    int peak = clock.elapsedMicroseconds - start;
    for (int id = 3; id <= contacts; id++) {
      if (budget.expired(clock.elapsedMicroseconds, doc.commits, 0) != null)
        break;
      final offset = Offset(0, (id - 2) * 2.0);
      final from = (id.isOdd ? b : a) + offset;
      final to = (id.isOdd ? a : b) + offset;
      final stamp = t + (id - 2) * 25000;
      final begin = clock.elapsedMicroseconds;
      attempted++;
      paper.down(
        PointerDownEvent(
          pointer: id,
          kind: PointerDeviceKind.stylus,
          buttons: kStylusContact,
          position: from,
          pressure: first.pressure,
          tilt: first.tilt,
          orientation: first.direction,
          timeStamp: at(stamp),
        ),
      );
      if (paper.active == id) accepted++;
      paper.drag(
        PointerMoveEvent(
          pointer: id,
          kind: PointerDeviceKind.stylus,
          buttons: kStylusContact,
          position: to,
          delta: to - from,
          pressure: next.pressure,
          tilt: next.tilt,
          orientation: next.direction,
          timeStamp: at(stamp + 8333),
        ),
      );
      paper.end(
        PointerUpEvent(
          pointer: id,
          kind: PointerDeviceKind.stylus,
          position: to,
          timeStamp: at(stamp + 16666),
        ),
      );
      peak = math.max(peak, clock.elapsedMicroseconds - begin);
    }
    row['contactsPlanned'] = contacts;
    row['contactsAttempted'] = attempted;
    row['contactsAccepted'] = accepted;
    row['peakFollowPacketUs'] = peak;
    row['followPacketUs'] = clock.elapsedMicroseconds - start;
    final after = t + (attempted - 2) * 25000;
    row['queuedAfterLift'] = paper._processing.queueLength;
    row['pendingAtPan'] = doc.wetStroke;
    final before = paper.pan;
    final begin = clock.elapsedMicroseconds;
    const d = Offset(7, 5);
    paper.down(
      PointerDownEvent(
        pointer: contacts + 1,
        kind: PointerDeviceKind.mouse,
        position: b,
        buttons: kMiddleMouseButton,
        timeStamp: at(after + 25000),
      ),
    );
    paper.drag(
      PointerMoveEvent(
        pointer: contacts + 1,
        kind: PointerDeviceKind.mouse,
        position: b + d,
        delta: d,
        buttons: kMiddleMouseButton,
        timeStamp: at(after + 33333),
      ),
    );
    paper.end(
      PointerUpEvent(
        pointer: contacts + 1,
        kind: PointerDeviceKind.mouse,
        position: b + d,
        timeStamp: at(after + 41666),
      ),
    );
    row['panDispatchUs'] = clock.elapsedMicroseconds - begin;
    row['panMoved'] = paper.pan != before;
    row['pendingAfterPan'] = doc.wetStroke;
  }

  Future<void> _measure(
    InkCase job,
    InkMode mode,
    InkReference ref,
    InkRow row, {
    int contacts = 1,
  }) async {
    final interact = contacts > 1;
    final doc = _paired && row['mode'] == 'earlyWorker'
        ? EarlyWorkerTestSketch(job)
        : _paired && mode == InkMode.viewport
        ? PreviousViewportTestSketch(job)
        : InkTestSketch(job, mode);
    if (_leaseBench) {
      doc.layerMemoryAllowance = _layerBytes;
      row['leaseLayerBytes'] = doc.layerMemoryAllowance;
    }
    final phases = _phased ? InkPhases(doc.elapsed, detailed: _timeline) : null;
    doc.phases = phases;
    setState(() {
      _case = job;
      _doc = doc;
      _measurements = CanvasMeasurements();
      _key = GlobalKey<_PaperState>();
    });
    await _binding.endOfFrame;
    if (!_running) return;
    final paper = _key.currentState!;
    final trail = paper._processing;
    final clock = doc.elapsed;
    final batches = <int>[];
    if (_leaseBench && row['mode'] == 'expandedLease') trail.ordered.experimentalLeaseCap = 320;
    if (_masks && row['mode'] == 'maskBatch') {
      trail.ordered.onMaskTrial = batches.add;
    }
    if (phases != null) {
      final idle = Stopwatch()..start();
      for (int i = 0; i < 4; i++) {
        await _binding.endOfFrame;
        if (!_running) return;
        phases.idleFrame(idle.elapsedMicroseconds);
        idle.reset();
      }
      trail.ordered.onContactTiming = phases.worker;
      trail.ordered.onTimeline = phases.trace?.job;
      trail.ordered.onPacketTiming = _timeline ? phases.packet : phases.cost;
      _measurements.phases = phases;
    }
    final blank = await _capture().timeout(
      const Duration(seconds: 1),
      onTimeout: () => null,
    );
    if (!_running) return;
    final snapshots =
        <
          ({
            int frame,
            int us,
            int pixels,
            InkReadback shot,
            bool worker,
            bool bridge,
            int sent,
            bool done,
          })
        >[];
    final captures = <Future<void>>[];
    final gaps = <int>[];
    final drainGaps = <int>[];
    final handlers = <int>[];
    int frame = 0, last = 0, backlog = 0, busy = 0, missing = 0;
    final rss = _rss();
    var peak = rss;
    int? lift;
    final budget = InkTrialBudget(_limit, contacts);
    String? timeout;
    int displayed = 0, bridged = 0;
    bool closed = false;
    int? firstWorker;
    void probe(
      int number,
      int stamp,
      bool worker,
      bool bridge,
      int sent,
      bool done,
    ) {
      if (blank == null || busy >= 2 || captures.length >= 18) {
        missing++;
        return;
      }
      busy++;
      final captureStart = _timeline ? dev.Timeline.now : 0;
      captures.add(
        _capture().then((shot) {
          busy--;
          // Readbacks may complete after the trial stopwatch has stopped.
          final origin = phases?.trace?.originUs;
          if (!closed && origin != null) {
            phases!.trace!.add('snapshot', captureStart - origin, dev.Timeline.now - captureStart);
          }
          if (closed) return;
          if (shot == null ||
              shot.width != blank.width ||
              shot.height != blank.height) {
            missing++;
            return;
          }
          snapshots.add((
            frame: number,
            us: stamp,
            shot: shot,
            pixels: shot.difference(blank),
            worker: worker,
            bridge: bridge,
            sent: sent,
            done: done,
          ));
        }),
      );
    }

    int point = 0;
    void callback(Duration _) {
      if (!_running || closed) return;
      final now = clock.elapsedMicroseconds;
      gaps.add(now - last);
      final up = lift;
      if (up != null &&
          (doc.commits.length < contacts || last < doc.committed!)) {
        drainGaps.add(now - math.max(last, up));
      }
      last = now;
      frame++;
      _frames.mark(
        _binding.platformDispatcher.frameData.frameNumber,
        row,
        frame,
      );
      final worker = trail.viewportFrames > displayed;
      displayed = trail.viewportFrames;
      final bridge = trail.handoffFrames > bridged;
      bridged = trail.handoffFrames;
      if (worker) firstWorker ??= now;
      phases?.frame(
        at: now,
        committed: doc.commits.length,
        lastCommit: doc.committed,
        pending: trail.queueLength,
        waiting: paper.pending.length,
        painted: _measurements.paints,
        engine: doc.paintTime.elapsedMicroseconds,
        workerRaster: trail.ordered.rasterUs,
        handoffs: trail.handoffFrames,
      );
      peak = math.max(peak, _rss());
      if (frame <= 7 ||
          point == job.points.length &&
              !snapshots.any((s) => s.sent == point) ||
          bridge ||
          worker && !snapshots.any((s) => s.worker) ||
          (phases == null
              ? doc.committed != null
              : doc.commits.length == contacts)) {
        probe(
          frame,
          now,
          worker,
          bridge,
          point,
          phases == null
              ? doc.committed != null
              : doc.commits.length == contacts,
        );
      }
    }

    Offset? previous;
    final list = job.points;
    const kind = PointerDeviceKind.stylus;
    Offset pos(RevealPoint sample) =>
        paper.origin +
        paper.rotate(sample.point * (paper.base * paper.zoom), paper.rotation);
    Duration at(int us) => Duration(microseconds: 1000000 + us);
    row['scale'] = paper.base * paper.zoom;
    row['paperSize'] = [paper.area.width, paper.area.height];
    clock.start();
    if (_timeline) {
      final at = dev.Timeline.now;
      if (at > 0) phases!.trace!.originUs = at - clock.elapsedMicroseconds;
    }
    // Use editor methods instead of dispatching global events. No pointer
    // can hit another page. Time stamps are independent of machine speed.
    while (_running) {
      if (_leaseBench && _overall.elapsed.inSeconds >= _suiteLimit) {
        _cancel('Time limit');
        return;
      }
      _binding.addPostFrameCallback(callback);
      final hadAll = point == list.length;
      if (phases != null) {
        if (!hadAll) {
          final stop = math.min(point + job.packet, list.length);
          while (point < stop) {
            final id = 1 + point ~/ 30;
            final down = point % 30 == 0;
            final s = list[point++];
            final p = pos(s);
            final start = phases.begin('input');
            if (down) {
              phases.starts.add(start);
              phases.attempts++;
              paper.down(
                PointerDownEvent(
                  pointer: id,
                  kind: kind,
                  buttons: kStylusContact,
                  pressure: s.pressure,
                  position: p,
                  timeStamp: at(s.micros),
                ),
              );
              if (paper.active == id) phases.accepted++;
            } else {
              paper.drag(
                PointerMoveEvent(
                  pointer: id,
                  kind: kind,
                  buttons: kStylusContact,
                  pressure: s.pressure,
                  position: p,
                  delta: p - previous!,
                  timeStamp: at(s.micros),
                ),
              );
            }
            phases.end('input', start);
            phases.events++;
            handlers.add(clock.elapsedMicroseconds - start);
            previous = p;
            if (point % 30 == 0) {
              final up = phases.begin('lift');
              phases.lifts.add(up);
              if (point == list.length) lift = up;
              paper.end(
                PointerUpEvent(
                  pointer: id,
                  kind: kind,
                  position: p,
                  timeStamp: at(s.micros + 16000),
                ),
              );
              phases.end('lift', up);
              phases.events++;
              handlers.add(clock.elapsedMicroseconds - up);
            }
            backlog = math.max(backlog, trail.queueLength);
            if (budget.expired(clock.elapsedMicroseconds, doc.commits, frame) !=
                null)
              break;
          }
        }
      } else {
        if (!hadAll) {
          final end = math.min(list.length, point + job.packet);
          while (point < end) {
            final s = list[point++];
            final p = pos(s);
            final start = clock.elapsedMicroseconds;
            if (previous == null) {
              paper.down(
                PointerDownEvent(
                  pointer: 1,
                  kind: kind,
                  position: p,
                  buttons: kStylusContact,
                  pressureMin: 0,
                  pressureMax: 1,
                  pressure: s.pressure,
                  tilt: s.tilt,
                  orientation: s.direction,
                  timeStamp: at(s.micros),
                ),
              );
            } else {
              paper.drag(
                PointerMoveEvent(
                  pointer: 1,
                  kind: kind,
                  position: p,
                  buttons: kStylusContact,
                  delta: p - previous,
                  pressureMin: 0,
                  pressureMax: 1,
                  pressure: s.pressure,
                  tilt: s.tilt,
                  orientation: s.direction,
                  timeStamp: at(s.micros),
                ),
              );
            }
            handlers.add(clock.elapsedMicroseconds - start);
            previous = p;
            backlog = math.max(backlog, trail.queueLength);
            if (clock.elapsedMilliseconds >= _limit) break;
          }
        }
        // The follow-up check sends both strokes before the next frame.
        // The original trial still lifts on the frame after the last move.
        if (lift == null &&
            (hadAll ||
                (interact &&
                    point == list.length &&
                    clock.elapsedMilliseconds < _limit))) {
          lift = clock.elapsedMicroseconds;
          paper.end(
            PointerUpEvent(
              pointer: 1,
              kind: kind,
              position: previous!,
              timeStamp: at(list.last.micros + 8333),
            ),
          );
          handlers.add(clock.elapsedMicroseconds - lift);
          if (interact && clock.elapsedMilliseconds < _limit) {
            _interact(paper, doc, row, list, pos, at, budget);
            backlog = math.max(backlog, trail.queueLength);
          }
        }
      }
      await _binding.endOfFrame;
      if (!_running) return;
      timeout = budget.expired(clock.elapsedMicroseconds, doc.commits, frame);
      if (timeout != null) break;
      if (lift != null && !doc.wetStroke && !trail.pending) break;
    }

    if (!_running) return;
    final drained = clock.elapsedMicroseconds;
    final commit = doc.committed;
    final timedOut = timeout != null || commit == null;
    // Post-frame work can commit after the submitted picture. Wait until
    // the next paper paint and pending texture uploads have settled.
    if (!timedOut) {
      for (int i = 0; i < 8; i++) {
        _binding.addPostFrameCallback(callback);
        await _binding.endOfFrame;
        if (!_running) return;
        if (paper.pending.isEmpty &&
            (phases == null ||
                (phases.lastPaint ?? -1) >= (phases.lastReady ?? 0)))
          break;
      }
    }
    final settled =
        !timedOut &&
        paper.pending.isEmpty &&
        (phases == null || (phases.lastPaint ?? -1) >= (phases.lastReady ?? 0));
    clock.stop();
    if (!settled) _drop();
    await Future.wait(captures)
        .timeout(const Duration(milliseconds: 500), onTimeout: () => []);
    closed = true;
    if (!_running) return;
    final finalShot = settled
        ? await _capture().timeout(
            const Duration(milliseconds: 500),
            onTimeout: () => null,
          )
        : null;
    if (!_running) return;
    snapshots.sort((a, b) => a.frame.compareTo(b.frame));
    final visible = snapshots.where((s) => s.pixels > 0);
    final first = visible.firstOrNull;
    final beforeCommit = visible.where((s) => !s.done);
    final completeInput = beforeCommit.where((s) => s.sent == list.length);
    final preview =
        completeInput.where((s) => s.worker).lastOrNull ??
        completeInput.lastOrNull ??
        beforeCommit.where((s) => s.worker).lastOrNull ??
        beforeCommit.lastOrNull;
    final now = clock.elapsedMicroseconds;
    final actual = switch (mode) {
      InkMode.throughput => doc.usedShapeRows ? 'Row cache' : 'Sliced',
      InkMode.visible => doc.usedVisibleRows ? 'Visible first' : 'Sliced',
      InkMode.viewport when trail.viewportFrames == 0 => 'Trace or final only',
      InkMode.stamps when trail.maskFrames == 0 => 'Trace or final only',
      InkMode.frame ||
      InkMode.preview when trail.traceFrames == 0 => 'Final only',
      _ => mode.label,
    };
    row.addAll({
      'status': timedOut ? 'timeout' : 'ok',
      if (phases != null) ...{
        'phases': phases.report(doc.commits),
        if (_timeline) 'gapP99Us': percentile(gaps, .99),
        'phaseComplete':
            !timedOut &&
            settled &&
            phases.accepted == contacts &&
            phases.events == contacts * 31 &&
            doc.commits.length == contacts &&
            doc.undoCount == contacts,
        'contactsPlanned': contacts,
        'contactsAttempted': phases.attempts,
        'contactsAccepted': phases.accepted,
        'stylusEvents': phases.events,
      },
      if (timedOut) 'timeoutReason': timeout ?? 'missing commit',
      'actual': actual,
      'fallback': actual != mode.label,
      'dispatched': point,
      'queuePeak': backlog,
      'schedulerQueuePeak': trail.queuePeak,
      'queuedContactsPeak': trail.followingPeak,
      'queueFullTriggers': trail.capacityHits,
      'incompatibleDowns': trail.incompatibleHits,
      'orderedWorker': {
        'completed': trail.ordered.completed,
        'fallbacks': trail.ordered.fallbacks,
        'rasterUs': trail.ordered.rasterUs,
        'planUs': trail.ordered.planUs,
        'turnaroundUs': trail.ordered.turnaroundUs,
        'applyUs': trail.ordered.applyUs,
        'sourceTilesSent': trail.ordered.sent,
        'sourceTilesReused': trail.ordered.reused,
        'changedTilesReceived': trail.ordered.received,
        'peakLeasedTiles': trail.ordered.peakTiles,
        if (_leaseBench) ...{
          'peakPlanned': trail.ordered.peakPlanned,
          'expandedLeases': trail.ordered.expandedLeases,
          'deniedExpandedLeases': trail.ordered.deniedExpandedLeases,
        },
      },
      'rasterTurns': trail.rasterTurns,
      'rasterTurnPeakUs': trail.peakTurnUs,
      'spareSlices': trail.spareSlices,
      'spareUs': trail.spareMicros,
      'sparePeakUs': trail.peakSpareMicros,
      'frames': frame,
      'firstCallbackUs': gaps.firstOrNull,
      'gapsUs': gaps,
      'gapP95Us': percentile(gaps),
      'peakGapUs': percentile(gaps, 1),
      'drainFrames': drainGaps.length,
      'drainGapsUs': drainGaps,
      'drainGapP95Us': percentile(drainGaps),
      'drainPeakGapUs': percentile(drainGaps, 1),
      if (interact) ...{
        'commitCount': doc.commits.length,
        'commitsUs': doc.commits,
        'undoSteps': doc.undoCount,
        'followingFrames': trail.followingFrames,
      },
      'dispatchPeakUs': percentile(handlers, 1),
      'dispatchP95Us': percentile(handlers),
      'engineUs': doc.paintTime.elapsedMicroseconds,
      'resumeCalls': doc.resumeCalls,
      'textureSubmissions': _measurements.textures,
      'textureBytes': _measurements.textureBytes,
      'textureSubmissionUs': _measurements.textureTime.elapsedMicroseconds,
      'textureSubmissionPeakUs': _measurements.texturePeakUs,
      'paperPaints': _measurements.paints,
      'finishUs': doc.finishTimes,
      'lastCommitToSettledUs': settled ? now - commit : null,
      'engineSlicePeakUs': percentile(doc.slices, 1),
      'engineSliceP95Us': percentile(doc.slices),
      'liftUs': lift,
      'commitUs': commit,
      'afterLiftUs': timedOut || doc.commits.length != contacts || lift == null
          ? null
          : commit - lift,
      'drainUs': drained,
      'settledUs': settled ? now : null,
      'rssBefore': rss,
      'peakRss': peak,
      'workerFrames': trail.viewportFrames,
      'workerRequested': trail.workerRequested,
      if (trail.workerRequested) ...{
        'workerGrid': [trail.workerWidth, trail.workerHeight],
        'workerStep': trail.workerStep,
        'workerUpdates': trail.workerUpdates,
        'workerDabs': trail.workerDabs,
      },
      'firstWorkerUs': firstWorker,
      'maskFrames': trail.maskFrames,
      'traceFrames': trail.traceFrames,
      'handoffFrames': trail.handoffFrames,
      'firstVisibleUs': first?.us,
      'firstVisibleFrame': first?.frame,
      'interimFrame': preview?.frame,
      'interimDispatched': preview?.sent,
      'interimIsWorker': preview?.worker,
      'readbackSize': blank == null ? null : [blank.width, blank.height],
      'missedReadbacks': missing + busy,
      'samples': [
        for (final s in snapshots)
          {
            'frame': s.frame,
            'us': s.us,
            'changed': s.pixels,
            'worker': s.worker,
            'bridge': s.bridge,
            'dispatched': s.sent,
            'committed': s.done,
          },
      ],
      'emptySamplesAfterInk': first == null
          ? null
          : snapshots
                .where((s) => s.frame > first.frame && s.pixels == 0)
                .length,
      if (finalShot != null && blank != null)
        'finalVisiblePixels': finalShot.difference(blank),
      if (finalShot != null && preview != null)
        'interimDiffPixels': finalShot.difference(preview.shot),
      if (!timedOut && !_leaseBench) ...ref.compare(doc),
    });
    if (_masks) {
      row['maskBatches'] = batches;
      row['peakGapOverlap'] = peakInkOverlap(row);
      if (row['mode'] == 'maskBatch') {
        final count = batches.fold<int>(0, (a, b) => a + b);
        row['actual'] = 'Shared mask · $count groups of 32';
        if (count == 0) row['fallback'] = true;
      }
    }
    if (_leaseBench && !timedOut) {
      row.addAll(await ref.compareLarge(doc, () => _running));
      if (!_running) return;
      row['peakGapOverlap'] = peakInkOverlap(row);
      if (mode == InkMode.viewport) {
        row['actual'] = '$actual · ${trail.ordered.completed}/$contacts worker · ${trail.ordered.expandedLeases} expanded';
        if (trail.ordered.fallbacks > 0 || (row['mode'] == 'expandedLease' && trail.ordered.expandedLeases == 0)) {
          row['fallback'] = true;
        }
      }
    }
    if (_paired || _masks || _leaseBench) {
      row['gapP99Us'] = percentile(gaps, .99);
      if (doc is EarlyWorkerTestSketch) {
        row['heldTurns'] = doc.turns;
        row['actual'] = 'Early worker · ${trail.ordered.completed}/8 · $actual';
        row['fallback'] = row['fallback'] == true || trail.ordered.completed != 8;
      }
      if (row['phaseComplete'] == true && doc.undoCount == contacts) {
        // Only after the last readback and outside all stroke timings.
        row.addAll(await ref.checkHistory(doc, row['tileSha256'] as String,
            contacts: contacts, running: () => _running));
      }
      if (row['historyMatches'] != true) row['phaseComplete'] = false;
    }
    // Keep thumbnail size bounded, independent of installed source sizes.
    if (!interact &&
        finalShot != null &&
        (job.id == 'texture-512' ||
            job.id == 'burst-65536' ||
            job.id == 'installed-0-96')) {
      row['settledPng'] = finalShot.png();
      if (preview != null) row['interimPng'] = preview.shot.png();
    }
  }

  Widget _paper(InkCase job, InkTestSketch doc) => IgnorePointer(
    child: RepaintBoundary(
      key: _picture,
      child: _Paper(
        key: _key,
        doc: doc,
        pageCamera: (
          zoom: job.zoom,
          rotation: job.rotation,
          pan: Offset.zero,
          fittedTurns: 0,
        ),
        showPhotoTransform: (_) async => false,
        canOnlyNavigate: () => false,
        edgeAxis: null,
        fitViewport: null,
        onStrokeEdge: (_) {},
        onOrientationChanged: () {},
        onEraseEnd: ({bool? changed}) {},
        onPhotoErase: (_) {},
        saveGestures: () async {},
        clipPlayback: _playback,
        onPlacingPhotos: (_) {},
        zoomPercent: _zoom,
        diagnostics: _measurements,
        shadowOpacity: 0,
        tipValue: _value,
        tipName: _name,
        onChanged: () {},
        tiltDegrees: _tilt,
        gestures: _gestures,
        onShortcut: (_, _) {},
        originalImageColors: false,
        selectionShape: SelectionShape.rectangle,
        selectionOperation: SelectionOperation.replace,
        drawingAction: null,
        modifyingSelection: false,
        onWand: (_) {},
        onSelection: () {},
      ),
    ),
  );

  Widget _progress(BuildContext context) {
    final job = _case, doc = _doc;
    return Column(
      children: [
        LinearProgressIndicator(
          value: _total == 0 ? null : _rows.length / _total,
        ),
        Expanded(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 576),
              child: AspectRatio(
                aspectRatio: 1.5,
                child: doc == null || job == null
                    ? const Center(child: Text('Preparing test canvas…'))
                    : _paper(job, doc),
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            children: [
              Text(
                _stop ??
                    '${_rows.length} of $_total  ·  ${doc is EarlyWorkerTestSketch ? "Early worker" : doc?.inkMode.label ?? ""}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              Text(
                job == null
                    ? 'Keep this screen open'
                    : '${_phased ? phaseLabel(job.id) : job.brush.name} · ${job.size} px',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _export(
    BuildContext source,
    bool share, {
    bool download = false,
  }) async {
    if (_exporting || download && _downloaded) return;
    setState(() {
      _exporting = true;
      _exportError = null;
    });
    final io = const {'phases', 'lease4k'}.contains(_report?['suite'])
        ? (dev.TimelineTask()..start('TipStroke/reportExport'))
        : null;
    try {
      if (download) {
        final result = await widget.store.download(_report!);
        _downloaded = true;
        _receipt =
            'Downloads/TipStroke/${result.name} · ${result.bytes} bytes verified';
      } else {
        final saved = await widget.store.export(source, _report!, share: share);
        if (saved && !share && mounted) {
          _notice(_android ? 'Report saved and verified' : 'Report saved');
        }
      }
    } catch (_) {
      _exportError = share ? 'Could not share. Your report is still here.' : 'Save could not be verified. Check the destination before retrying. You can still share or copy the report.';
    } finally {
      io?.finish();
      if (mounted) setState(() => _exporting = false);
    }
  }

  void _notice(String message) {
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _copy() async {
    try {
      await Clipboard.setData(ClipboardData(text: _report!['summary']));
      if (mounted) _notice('Summary copied');
    } catch (_) {
      if (mounted) _notice('Could not copy the summary');
    }
  }

  Widget _row(InkRow row) {
    Widget shot(String key) {
      final data = row[key];
      if (data is! String) return const Center(child: Text('No sample'));
      return Image.memory(base64Decode(data), fit: BoxFit.contain);
    }

    final diff = row['differentPixels'];
    final status = row['status'] != 'ok'
        ? row['status']
        : row['phaseComplete'] == false
        ? 'Incomplete'
        : row['sameInput'] == false
        ? 'Input differs'
        : diff == null
        ? 'No reference'
        : diff != 0
        ? '$diff changed pixels'
        : row['paintedPixels'] == 0
        ? 'No mark'
        : 'Identical';
    String time(String key) => inkMs(row[key]);
    final label =
        InkMode.values.where((e) => e.name == row['mode']).firstOrNull?.label ??
        (row['mode'] == 'expandedLease' ? 'Expanded worker' : row['mode'] == 'maskBatch' ? 'Shared mask' : row['mode'] == 'earlyWorker' ? 'Early worker' : row['mode']);
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '$label · $status',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          Text(
            '${row["actual"] ?? "Unconfirmed"} · first ${time("firstVisibleUs")} ms · commit ${time("commitUs")} ms',
          ),
          Text(
            'Frame p95 ${time("gapP95Us")} ms · peak ${time("peakGapUs")} ms · engine ${time("engineUs")} ms · after lift ${time("afterLiftUs")} ms',
          ),
          if (row['drainPeakGapUs'] != null)
            Text(
              'After lift · frame gap p95 ${time("drainGapP95Us")} ms · peak ${time("drainPeakGapUs")} ms',
            ),
          if (row.containsKey('pair'))
            Text('Frame p99 ${time("gapP99Us")} ms · undo and redo ${row["historyMatches"] == true ? "matched" : "unverified"}'),
          if (row.containsKey('leaseLayerBytes'))
            Text('Settled ${time("settledUs")} ms · ${row["orderedWorker"]["fallbacks"]} worker fallbacks · ${row["orderedWorker"]["peakLeasedTiles"]} peak tiles · peak RSS ${((row["peakRss"] as num) / 1048576).toStringAsFixed(1)} MiB'),
          if (row['phases'] case final Map trace)
            Text(
              '${row["contactsAccepted"]}/${row["contactsPlanned"] ?? 8} accepted · ${row["commitCount"]} commits · worst wait ${inkMs(trace["peakDebtUs"])} ms\n'
              'Worker raster ${inkMs(row["orderedWorker"]["rasterUs"])} ms · apply ${inkMs(row["orderedWorker"]["applyUs"])} ms\n'
              'Images ${trace["imagesReady"]}/${trace["imageRequests"]} ready · settled ${time("lastCommitToSettledUs")} ms after commit',
            ),
          if (row['interaction'] case final InkRow p)
            Text(
              'Second stroke and pan · ${inkInteractionOK(p) ? "identical" : "unverified or failed"} · down ${inkMs(p["nextDownUs"])} ms${p["buffered"] == true ? " (queued)" : ""} · pan ${inkMs(p["panDispatchUs"])} ms${p["pendingAfterPan"] == true ? " during drain" : ""}',
            ),
          if ((row['timedFrames'] ?? 0) > 0)
            Text(
              'Build p95 ${time("buildP95Us")} ms · raster p95 ${time("rasterP95Us")} ms · ${row["timedFrames"]} matched frames',
            ),
          if (row['mode'] == 'viewport')
            Text(
              'Worker frames ${row["workerFrames"] ?? 0} · upload bridge ${row["handoffFrames"] ?? 0}',
            ),
          if (row['status'] == 'ok' && row['settledUs'] == null)
            const Text('Tile upload still pending at last check'),
          if (row['settledPng'] != null)
            Row(
              children: [
                Expanded(
                  child: Column(
                    children: [
                      Text(
                        row['interimDispatched'] == row['points']
                            ? 'Interim'
                            : 'Partial input',
                      ),
                      shot('interimPng'),
                    ],
                  ),
                ),
                Expanded(
                  child: Column(
                    children: [const Text('Final'), shot('settledPng')],
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _table(InkRow report) {
    final theme = Theme.of(context).textTheme;
    final modes = (report['groups'] as List).cast<InkRow>();
    TableRow line(List<String> values, {bool header = false}) => TableRow(
      children: [
        for (final (index, value) in values.indexed)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 4),
            child: Text(
              value,
              textAlign: index == 0 ? TextAlign.start : TextAlign.end,
              style: header ? theme.labelLarge : theme.bodySmall,
            ),
          ),
      ],
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = math.max(
          math.min(constraints.maxWidth, 620.0),
          MediaQuery.textScalerOf(context).scale(12) * 28,
        );
        return Align(
          alignment: AlignmentDirectional.centerStart,
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SizedBox(
              width: width,
              child: Table(
                border: TableBorder(
                  horizontalInside: Divider.createBorderSide(context),
                ),
                columnWidths: const {
                  0: FlexColumnWidth(1.9),
                  4: FlexColumnWidth(1.36),
                },
                defaultVerticalAlignment: TableCellVerticalAlignment.middle,
                children: [
                  line([
                    'Mode',
                    'First',
                    'Gap',
                    'Lift',
                    'Fallback',
                  ], header: true),
                  for (final m in modes)
                    line([
                      m['mode'],
                      inkMs(m['firstVisibleUs']),
                      inkMs(m['gapP95Us']),
                      inkMs(m['afterLiftUs']),
                      '${m["fallbacks"]}/${m["runs"]}',
                    ]),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _results(BuildContext context) {
    final report = _report;
    if (report == null)
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Text(
            _error ??
                'No saved test yet. Run a quick test from Brush rendering.',
          ),
        ),
      );
    final rows = (report['rows'] as List).cast<InkRow>();
    final groups = rows.map((r) => r['case']).toSet();
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (!_saved)
          const Text('Local save failed. You can still export the report.'),
        if (_error != null) Text(_error!),
        Text(
          report['headline'] ?? report['summary'],
          style: Theme.of(context).textTheme.titleSmall,
        ),
        if (report['timelineVersion'] == 1)
          const Text('Timeline included in JSON. Times are Flutter samples. GPU presentation and garbage collection are unavailable.'),
        if (report['device'] case final Map device)
          Text(
            '${device["device"]} · ${report["suite"]} · ${((report["elapsedMs"] as num) / 1000).toStringAsFixed(1)} s',
          ),
        Wrap(
          spacing: 8,
          children: [
            TextButton(onPressed: _copy, child: const Text('Copy summary')),
            if (_android)
              TextButton(
                onPressed: _exporting || _downloaded
                    ? null
                    : () => _export(context, false, download: true),
                child: Text(
                  _downloaded ? 'Downloaded' : 'Save JSON to Downloads',
                ),
              ),
            for (final share in [false, true])
              Builder(
                builder: (ctx) => TextButton(
                  onPressed: _exporting ? null : () => _export(ctx, share),
                  child: Text(
                    share
                        ? 'Share JSON'
                        : _android
                        ? 'Save as…'
                        : 'Save JSON',
                  ),
                ),
              ),
          ],
        ),
        if (_exporting) const LinearProgressIndicator(),
        if (_receipt != null) Text(_receipt!),
        if (_exportError != null)
          Text(
            _exportError!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        const Divider(),
        if (report['comparison'] == 'lease-abba-4k-v1' && rows.isNotEmpty)
          Text('${report["leaseVerified"] == true ? "Two matched 4K pairs verified" : "Inconclusive"} · ${rows.first["brush"]} · Standard reference, then Viewport and Expanded worker in both orders. Test canvas only.')
        else if (report['comparison'] == 'mask-word-abba-baab-v1' && rows.isNotEmpty)
          Text('${report["masksVerified"] == true ? "Four matched pairs verified" : "Inconclusive"} · ${rows.first["brush"]} · Standard reference, then four pairs of Viewport and Shared mask on scratch paper. A zero group count means the candidate did not run.')
        else if (report['comparison'] != null && rows.isNotEmpty)
          Text('${rows.first["brush"]} · Standard reference, then previous Viewport and Early worker (current Viewport) in both orders. Test canvas only.'),
        if (report['groups'] is List) _table(report),
        const SizedBox(height: 12),
        const Text(
          'Times in ms. First is the median time to a sampled change, Gap the 95th percentile between frames and Lift the median from release to commit. Fallback counts runs where the requested path was not seen. A dash means no sample.',
        ),
        const SizedBox(height: 8),
        Text(
          report['suite'] == 'lease4k'
              ? 'Four strokes per trial. Lift starts at the last release. A worker fallback finishes the same ink on the editor thread. Display latency is unmeasured.'
              : report['suite'] == 'phases'
              ? 'Eight strokes per row. Lift starts at the last release. Open a brush for peak wait and image readiness. Display latency is unmeasured.'
              : 'Sampling adds overhead. Display latency is unmeasured. JSON includes tip names and test strokes.',
        ),
        const SizedBox(height: 12),
        for (final id in groups)
          Builder(
            builder: (_) {
              final group = rows.where((r) => r['case'] == id).toList();
              final item = group.first;
              return ExpansionTile(
                title: Text('${item["brush"]} · ${item["size"]} px'),
                subtitle: Text(
                  '${group.length} ${report['comparison'] == null ? 'modes' : 'trials'} · ${item["zoom"]}× · ${item["rotation"] == 0 ? "fit" : "rotated"}',
                ),
                childrenPadding: const EdgeInsets.all(12),
                children: [for (final row in group) _row(row)],
              );
            },
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) _cancel('Cancelled');
    },
    child: Scaffold(
      appBar: AppBar(
        title: Text(
          _busy
              ? (_leaseBench ? '4K comparison' : _masks ? 'Mask comparison' : _timeline ? 'Eight strokes + timeline' : _paired ? 'Worker comparison' : _phased
                    ? 'Eight-stroke test'
                    : _long
                    ? 'Stress test'
                    : 'Brush test')
              : 'Rendering report',
        ),
        automaticallyImplyLeading: !_busy,
        actions: [
          if (_busy && widget.action != InkTestAction.latest)
            TextButton(
              onPressed: _stop == null ? () => _cancel('Cancelled') : null,
              child: const Text('Cancel'),
            ),
        ],
      ),
      body: SafeArea(child: _busy ? _progress(context) : _results(context)),
    ),
  );
}
