import 'dart:developer' as dev;

/// A trial owns one clock. Never retain artwork, coordinates or image handles.
class InkPhases {
  InkPhases(this.clock);
  final Stopwatch clock;
  int get now => clock.elapsedMicroseconds;
  final _costs = <String, _Costs>{};
  final _gaps = <String, _Costs>{};
  final _seen = <int>{};
  final _frames = <List<int>>[];
  final _workers = <List<int>>[];
  final lifts = <int>[];
  final starts = <int>[];
  final idle = <int>[];
  int _idleEnd = 0;
  void idleFrame(int gap) {
    idle.add(gap);
    _idleEnd += gap;
    (_gaps['idle'] ??= _Costs()).add(gap, _idleEnd);
  }

  int attempts = 0, accepted = 0, events = 0, requested = 0, ready = 0;
  int _frameCount = 0, _last = 0, _peak = -1;
  List<int>? _slowest;
  int? firstReady, lastReady, lastPaint;
  int begin(String name) {
    dev.Timeline.startSync('TipStroke/$name');
    return now;
  }

  void end(String name, int start) {
    final at = now;
    dev.Timeline.finishSync();
    if (!clock.isRunning) return;
    cost(name, at - start);
    if (name == 'paperPaint') lastPaint = at;
  }

  void cost(String name, int us) {
    (_costs[name] ??= _Costs()).add(us, now);
  }

  int request(int tile) {
    _seen.add(tile);
    requested++;
    return now;
  }

  void imageReady(int request, {required bool synchronous}) {
    if (!clock.isRunning) return;
    final at = now;
    firstReady ??= at;
    lastReady = at;
    ready++;
    cost(synchronous ? 'syncImage' : 'asyncImage', at - request);
  }

  // One row per finished worker contact. Turnaround includes isolate
  // scheduling. The residual must not be labelled as time spent copying.
  void worker(int plan, int raster, int apply, int turn) {
    _workers.add([now, plan, raster, apply, turn]);
  }

  void frame({
    required int at,
    required int committed,
    required int? lastCommit,
    required int pending,
    required int waiting,
    required int painted,
    required int engine,
    required int workerRaster,
    required int handoffs,
  }) {
    final gap = at - _last;
    final phase = lifts.length < 8 || _last < lifts.last
        ? 'input'
        : committed < 8 || _last < (lastCommit ?? 0)
        ? 'drain'
        : 'settle';
    (_gaps[phase] ??= _Costs()).add(gap, at);
    _last = at;
    final row = [
      ++_frameCount,
      at,
      gap,
      events,
      lifts.length,
      committed,
      pending,
      waiting,
      requested,
      ready,
      painted,
      engine,
      workerRaster,
      handoffs,
    ];
    if (_frames.length < 512) _frames.add(row);
    if (gap > _peak) {
      _peak = gap;
      _slowest = row;
    }
  }

  Map<String, dynamic> report(List<int> commits) {
    final debt = <int>[
      for (var i = 0; i < commits.length && i < lifts.length; i++)
        commits[i] - lifts[i],
    ];
    return {
      'version': 1,
      'idleFrameGapsUs': idle,
      'downsUs': starts,
      'liftsUs': lifts,
      'debtsUs': debt,
      'peakDebtUs': debt.isEmpty ? null : (debt.toList()..sort()).last,
      'gaps': {for (final e in _gaps.entries) e.key: e.value.report()},
      'costs': {for (final e in _costs.entries) e.key: e.value.report()},
      'imageRequests': requested,
      'uniqueTiles': _seen.length,
      'repeatTileRequests': requested - _seen.length,
      'imagesReady': ready,
      'firstReadyUs': firstReady,
      'lastReadyUs': lastReady,
      'lastPaperPaintUs': lastPaint,
      'workerColumns': [
        'doneUs',
        'planUs',
        'rasterUs',
        'applyUs',
        'turnaroundUs',
      ],
      'workerContacts': _workers,
      'frameColumns': [
        'number',
        'endUs',
        'gapUs',
        'events',
        'lifts',
        'commits',
        'pendingSamples',
        'pendingImages',
        'requested',
        'ready',
        'paints',
        'engineUs',
        'workerRasterUs',
        'handoffs',
      ],
      'slowestFrame': _slowest,
      'frames': _frames,
      'omittedFrames': _frameCount - _frames.length,
    };
  }
}

class _Costs {
  int _count = 0, _sum = 0, _peak = -1, _peakAt = 0;
  final _samples = <int>[];
  void add(int us, int at) {
    _count++;
    _sum += us;
    if (us > _peak) {
      _peak = us;
      _peakAt = at;
    }
    if (_samples.length < 2048) _samples.add(us);
  }

  Map<String, int> report() {
    final sorted = _samples.toList()..sort();
    return {
      'count': _count,
      'sumUs': _sum,
      'peakUs': _peak,
      'peakEndUs': _peakAt,
      'p95Us': sorted[(sorted.length * .95).ceil() - 1],
      'p95Samples': sorted.length,
    };
  }
}
