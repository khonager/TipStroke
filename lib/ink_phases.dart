import 'dart:developer' as dev;

/// A trial owns one clock. Never retain artwork, coordinates or image handles.
class InkPhases {
  InkPhases(this.clock, {bool detailed = false})
    : trace = detailed ? InkTimeline() : null;
  final InkTimeline? trace;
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
    trace?.add(name, start, at - start);
    cost(name, at - start);
    if (name == 'paperPaint') lastPaint = at;
  }

  void packet(String name, int us) {
    final at = now;
    trace?.add(name, at - us, us);
    cost(name, us);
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
    trace?.add(synchronous ? 'syncImage' : 'asyncImage', request, at - request);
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
      if (trace != null) 'timeline': trace!.report(),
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


/// Bounded numeric spans on the scratch trial clock. Entries are appended
/// on completion so asynchronous image requests may appear out of order.
class InkTimeline {
  static const capacity = 2048;
  final _spans = <String, List<int>>{};
  final _jobs = <List<int>>[];
  int _count = 0, _dropped = 0;
  int? originUs;

  void add(String name, int at, int duration) {
    // Reserve space for every input and lift even on texture-heavy trials.
    final limit = name == 'input' || name == 'lift' ? capacity : capacity - 248;
    if (_count >= limit) {
      _dropped++;
      return;
    }
    _count++;
    (_spans[name] ??= <int>[])..add(at)..add(duration);
  }

  void job(List<int> marks) {
    final origin = originUs;
    if (origin == null || marks.length != 7 || _jobs.length >= 8 ||
        marks.first < origin ||
        !Iterable<int>.generate(6).every((i) => marks[i] <= marks[i + 1])) {
      _dropped++;
      return;
    }
    _jobs.add([for (final t in marks) t - origin]);
  }

  Map<String, dynamic> report() => {
    'originUs': originUs,
    'spansUs': _spans,
    'omitted': _dropped,
    'workerColumnsUs': ['queued','planStart','rasterStart','rasterEnd',
      'packetsSent','applyStart','applyEnd'],
    'workers': _jobs,
  };
}
