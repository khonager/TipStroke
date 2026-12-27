import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui';

import 'package:crypto/crypto.dart';
import 'package:image/image.dart' as image;

import 'desk_stroke.dart';
import 'ink_mode.dart';
import 'ink_cases.dart';
import 'ink_phases.dart';
import 'selection_geometry.dart';
import 'sketch.dart';

// Identify the exact local recipe, including its sources, without exporting it.
String inkRecipeHash(InkCase job) =>
    sha256.convert(utf8.encode(jsonEncode(job.brush.package()))).toString();

/// The isolated paper times engine calls excluding waits, editor dispatch,
/// and readback. Measure nested resumes only once.
class InkTestSketch extends Sketch {
  InkTestSketch(InkCase job, InkMode mode)
    : seed = job.seed,
      super(width: job.width, height: job.height) {
    inkMode = mode;
    tool = DrawingTool.pen;
    libraryBrush = job.brush;
    size = job.size.toDouble();
    color = job.color;
    retainLastStroke = true;
  }
  final int seed;
  InkPhases? phases;
  final paintTime = Stopwatch();
  final elapsed = Stopwatch();
  final commits = <int>[];
  final finishTimes = <int>[];
  int? get committed => commits.lastOrNull;
  int resumeCalls = 0;
  final slices = <int>[];
  final input = <List<num>>[];
  T _measure<T>(T Function() body) {
    if (paintTime.isRunning) return body();
    final trace = phases;
    final start = trace?.begin('engine');
    final prior = paintTime.elapsedMicroseconds;
    paintTime.start();
    try {
      return body();
    } finally {
      paintTime.stop();
      if (start != null) trace!.end('engine', start);
      slices.add(paintTime.elapsedMicroseconds - prior);
    }
  }

  @override
  void start(
    Offset point,
    double pressure,
    double tilt,
    double direction, {
    double canvasScale = 1,
    DeskStroke? desk,
    int? colorSeed,
    bool Function()? deadline,
  }) {
    input.add([point.dx, point.dy, pressure, tilt, direction, strokeSpeed]);
    _measure(
      () => super.start(
        point,
        pressure,
        tilt,
        direction,
        canvasScale: canvasScale,
        desk: desk,
        colorSeed: seed,
        deadline: deadline,
      ),
    );
  }

  @override
  void recordRenderedPoint(RevealPoint sample) {
    input.add([
      sample.point.dx,
      sample.point.dy,
      sample.pressure,
      sample.tilt,
      sample.direction,
      sample.speed,
    ]);
    super.recordRenderedPoint(sample);
  }

  @override
  void extend(
    Offset point,
    double pressure,
    double tilt,
    double direction, {
    bool Function()? deadline,
  }) {
    input.add([point.dx, point.dy, pressure, tilt, direction, strokeSpeed]);
    _measure(
      () => super.extend(point, pressure, tilt, direction, deadline: deadline),
    );
  }

  @override
  void stampTap(bool Function() deadline) =>
      _measure(() => super.stampTap(deadline));
  @override
  void resumeStamps([bool Function()? deadline]) {
    resumeCalls++;
    _measure(() => super.resumeStamps(deadline));
  }

  @override
  bool finish({PixelSelection? selectedBefore, PixelSelection? selectedAfter}) {
    final start = phases?.begin('finish');
    final before = paintTime.elapsedMicroseconds;
    final changed = _measure(
      () => super.finish(
        selectedBefore: selectedBefore,
        selectedAfter: selectedAfter,
      ),
    );
    if (start != null) phases!.end('finish', start);
    commits.add(elapsed.elapsedMicroseconds);
    finishTimes.add(paintTime.elapsedMicroseconds - before);
    return changed;
  }

  String get inputHash =>
      sha256.convert(utf8.encode(jsonEncode(input))).toString();
}

/// Created only by the development benchmark on a fresh, private canvas.
/// The scheduler never reads a preference or changes a drawing's mode.
final class EarlyWorkerTestSketch extends InkTestSketch {
  EarlyWorkerTestSketch(InkCase job) : super(job, InkMode.viewport);
  int turns = 0;
}

/// Frozen scheduling control for the paired test only.
final class PreviousViewportTestSketch extends InkTestSketch {
  PreviousViewportTestSketch(InkCase job) : super(job, InkMode.viewport);
}

class _Digest implements Sink<Digest> {
  late Digest value;
  @override
  void add(Digest data) => value = data;
  @override
  void close() {}
}

/// Borrow the finished Standard tiles for this case without flattening.
/// Hash in 128 px tile order including holes.
class InkReference {
  static final _empty = Uint32List(Sketch.tilePixels);
  List<Uint32List?>? _tiles;
  String? _input;
  String? _undoHash;
  // Hashing three 64 MiB frames is outside the trial. Yield between chunks
  // on 4K so cancellation and memory-pressure notifications can still run.
  Future<Map<String, dynamic>> checkHistory(InkTestSketch doc, String finalHash,
      {required int contacts, required bool Function() running}) async {
    doc.undo();
    final undo = await _tileHash(doc, contacts == 4 ? running : null);
    final stepped = doc.undoCount == contacts - 1 && doc.redoCount == 1;
    doc.redo();
    final redo = await _tileHash(doc, contacts == 4 ? running : null);
    if (doc.inkMode == InkMode.baseline && stepped && redo == finalHash) {
      _undoHash = undo;
      // Undo may have swapped tile storage since the initial comparison.
      _tiles = [
        for (int k = 0; k < doc.columns * doc.rows; k++) doc.rawPaintTile(k, 0),
      ];
    }
    return {
      'undoSha256': undo,
      'redoSha256': redo,
      'historyMatches':
          stepped &&
          doc.undoCount == contacts &&
          doc.redoCount == 0 &&
          _undoHash == undo &&
          redo == finalHash,
    };
  }

  Future<String> _tileHash(InkTestSketch doc, bool Function()? running) async {
    final digest = _Digest();
    final sink = sha256.startChunkedConversion(digest);
    for (int k = 0; k < doc.tileCount; k++) {
      if (running != null && k % 8 == 0) {
        await Future<void>.delayed(Duration.zero);
        if (!running()) throw StateError('Cancelled');
      }
      sink.add(Uint8List.sublistView(doc.rawPaintTile(k, 0) ?? _empty));
    }
    sink.close();
    return digest.value.toString();
  }

  Future<Map<String, dynamic>> compareLarge(
      InkTestSketch doc, bool Function() running) async {
    final hash = await _tileHash(doc, running);
    return _compare(doc, hash);
  }

  Map<String, dynamic> compare(InkTestSketch doc) => _compare(doc, null);

  Map<String, dynamic> _compare(InkTestSketch doc, String? largeDigest) {
    final baseline = doc.inkMode == InkMode.baseline;
    final samples = doc.inputHash;
    final reference = _tiles;
    if (baseline) {
      _tiles = [
        for (int k = 0; k < doc.columns * doc.rows; k++) doc.rawPaintTile(k, 0),
      ];
      _input = samples;
    }
    int painted = 0, diff = 0;
    final digest = _Digest();
    final sink = largeDigest == null ? sha256.startChunkedConversion(digest) : null;
    for (int k = 0; k < doc.columns * doc.rows; k++) {
      final tile = doc.rawPaintTile(k, 0) ?? _empty;
      final original = reference?[k] ?? _empty;
      sink?.add(Uint8List.sublistView(tile));
      if (identical(tile, _empty) && identical(original, _empty)) continue;
      for (int i = 0; i < tile.length; i++) {
        if (tile[i] >>> 24 != 0) painted++;
        if (reference != null && tile[i] != original[i]) diff++;
      }
    }
    sink?.close();
    final captured = InkReplay.last(doc, doc.contactId, doc.artworkRevision);
    return {
      'paintedPixels': painted,
      'tileSha256': largeDigest ?? digest.value.toString(),
      'inputSha256': samples,
      'inputSamples': doc.input.length,
      'replayCount': captured?.count,
      'actualSeed': doc.guideSeed,
      'sameInput': _input == null ? null : _input == samples,
      'differentPixels': baseline || reference != null ? diff : null,
    };
  }
}

int? percentile(Iterable<int> values, [double p = .95]) {
  final sorted = values.toList()..sort();
  return sorted.isEmpty
      ? null
      : sorted[(sorted.length * p).ceil().clamp(1, sorted.length) - 1];
}

String inkMs(num? us) => us == null ? '–' : (us / 1000).toStringAsFixed(1);

/// A small readback of the test paper. Detect changes from the empty
/// frame without assuming a specific brush color.
class InkReadback {
  InkReadback(this.rgba, this.width, this.height);
  final Uint8List rgba;
  final int width, height;
  int difference(InkReadback other) {
    if (width != other.width || height != other.height)
      throw StateError('Viewport changed');
    int count = 0;
    for (int i = 0; i < rgba.length; i += 4) {
      for (int c = 0; c < 4; c++) {
        if ((rgba[i + c] - other.rgba[i + c]).abs() > 3) {
          count++;
          break;
        }
      }
    }
    return count;
  }

  String png() => base64Encode(
    image.encodePng(
      image.Image.fromBytes(
        width: width,
        height: height,
        bytes: rgba.buffer,
        bytesOffset: rgba.offsetInBytes,
        numChannels: 4,
      ),
      level: 1,
    ),
  );
}

/// The sustained check sends four pairs before the next frame. Only an
/// actual commit buys another interval. Samples or UI pumps never do.
class InkTrialBudget {
  const InkTrialBudget(this.trialMs, this.contacts);
  final int trialMs, contacts;
  int get _pairs => contacts == 8 ? 4 : 1;
  int get maxMs => trialMs * _pairs;

  String? expired(int elapsedUs, List<int> commits, int frame) {
    if (elapsedUs >= maxMs * 1000) return 'trial';
    if (_pairs > 1) {
      var last = 0;
      for (final at in commits) {
        if (at - last >= trialMs * 1000) return 'no progress';
        last = at;
      }
      if (elapsedUs - last >= trialMs * 1000) return 'no progress';
    }
    if (frame > 500 * _pairs) return 'frame limit';
    return null;
  }
}

typedef InkRow = Map<String, dynamic>;
bool inkInteractionOK(InkRow p) =>
    p['status'] == 'ok' &&
    p['nextAccepted'] == true &&
    p['panMoved'] == true &&
    p['commitCount'] == 2 &&
    p['undoSteps'] == 2 &&
    (p['paintedPixels'] as int? ?? 0) > 0 &&
    p['sameInput'] == true &&
    p['differentPixels'] == 0;

Map<String, dynamic> inkSummary(List<InkRow> rows, String state, int total) {
  final runs = rows.where((r) => r['status'] == 'ok').toList();
  final failed = rows.where((r) => r['status'] == 'timeout').length;
  final errors = rows.where((r) => r['status'] == 'error').length;
  final mismatches = runs
      .where(
        (r) =>
            r['phaseComplete'] == false ||
            r['sameInput'] == false ||
            (r['differentPixels'] as int? ?? 0) > 0,
      )
      .length;
  final missing = runs.where((r) => r['differentPixels'] == null).length;
  final blank = runs.where((r) => r['paintedPixels'] == 0).length;
  final probes = rows.map((r) => r['interaction']).whereType<InkRow>();
  final bursts = rows.map((r) => r['sustained']).whereType<InkRow>();
  final attempts = [...rows, ...probes, ...bursts];
  int sum(String key) => attempts.fold(0, (n, r) => n + (r[key] as int? ?? 0));
  final full = sum('queueFullTriggers'), blocked = sum('incompatibleDowns');
  final issues = probes.where((p) => !inkInteractionOK(p)).length;
  final groups = <InkRow>[];
  final text = StringBuffer(
    'TipStroke · Brush rendering · $state\n${rows.length}/$total trials · $failed timed out · $errors errors · $blank no mark\n$mismatches mismatches · $missing without reference\n',
  );
  if (probes.isNotEmpty)
    text.writeln(
      '${probes.length} follow-up checks · $issues unverified or failed',
    );
  final burstTimeouts = bursts.where((b) => b['status'] == 'timeout').length;
  if (burstTimeouts > 0) {
    text.writeln('Eight-stroke checks timed out · $burstTimeouts');
  }
  final headline = text.toString().trimRight();
  if (bursts.isNotEmpty) {
    for (final b in bursts) {
      final checked =
          b['status'] == 'ok' &&
          b['contactsAccepted'] == 8 &&
          b['commitCount'] == 8 &&
          b['undoSteps'] == 8 &&
          b['panMoved'] == true &&
          b['sameInput'] == true &&
          b['differentPixels'] == 0;
      final result = b['status'] == 'timeout'
          ? "timed out (${b['timeoutReason'] ?? 'budget'})"
          : "${inkMs(b['afterLiftUs'])} ms from first lift${checked ? '' : ' · check failed'}";
      text.writeln(
        "${b['mode']} · ${b['contactsAccepted'] ?? 0}/8 accepted · "
        "${b['commitCount'] ?? 0} commits · $result",
      );
    }
  }
  text.writeln('$full queue-full events · $blocked incompatible contacts');
  text.writeln(
    'Median first visible sample / p95 frame gap / median lift to commit (ms)',
  );
  for (final mode in [
    for (final m in InkMode.values) (name: m.name, label: m.label),
    (name: 'maskBatch', label: 'Shared mask'),
    (name: 'expandedLease', label: 'Expanded worker'),
    (name: 'earlyWorker', label: 'Early worker'),
  ]) {
    final group = runs.where((r) => r['mode'] == mode.name).toList();
    if (group.isEmpty) continue;
    int? median(String key) {
      final samples = group.map((r) => r[key]).whereType<int>();
      if (group.first.containsKey('maskBatches') && samples.isNotEmpty) {
        final sorted = samples.toList()..sort();
        return ((sorted[(sorted.length-1) ~/ 2] + sorted[sorted.length ~/ 2]) / 2).round();
      }
      if (group.first.containsKey('pair') && samples.length == 2) {
        return ((samples.first + samples.last) / 2).round();
      }
      return percentile(samples, .5);
    }
    final first = median('firstVisibleUs'), drain = median('afterLiftUs');
    final gaps = group.expand((r) => (r['gapsUs'] as List).cast<int>());
    final gap = percentile(gaps);
    final fallbacks = group.where((r) => r['fallback'] == true).length;
    int? peak(String key) =>
        percentile(group.map((r) => r[key]).whereType<int>(), 1);
    final follow = probes.where((p) => p['mode'] == mode.name).firstOrNull;
    groups.add({
      'mode': mode.label,
      'runs': group.length,
      'firstVisibleUs': first,
      'gapP95Us': gap,
      'gapP99Us': percentile(gaps, .99),
      'peakGapUs': percentile(gaps, 1),
      if (group.first.containsKey('maskBatches') || group.first.containsKey('leaseLayerBytes')) 'peakRss': peak('peakRss'),
      'afterLiftUs': drain,
      'p95AfterLiftUs': percentile(
        group.map((r) => r['afterLiftUs']).whereType<int>(),
      ),
      'worstAfterLiftUs': peak('afterLiftUs'),
      'drainPeakGapUs': peak('drainPeakGapUs'),
      if (follow != null) ...{
        'nextDownUs': follow['nextDownUs'],
        'panDispatchUs': follow['panDispatchUs'],
        'interactionOK': inkInteractionOK(follow),
        'interactionPeakGapUs': follow['drainPeakGapUs'],
        'twoStrokeDebtUs': follow['afterLiftUs'],
      },
      'commitUs': median('commitUs'),
      'engineUs': median('engineUs'),
      'fallbacks': fallbacks,
    });
    text.writeln(
      '${mode.label}  ${inkMs(first)} / ${inkMs(gap)} / ${inkMs(drain)}  (n=${group.length}${fallbacks > 0 ? ", $fallbacks fallback" : ""})',
    );
  }
  bool? leaseVerified;
  if (rows.any((r) => r.containsKey('leaseLayerBytes'))) {
    const order = ['baseline', 'viewport', 'expandedLease', 'expandedLease', 'viewport'];
    leaseVerified = state == 'Complete' && rows.length == 5 && rows.indexed.every((item) {
      final (i, r) = item;
      final worker = r['orderedWorker'];
      return r['mode'] == order[i] && (r['paintedPixels'] ?? 0) > 0 && r['phaseComplete'] == true &&
          r['historyMatches'] == true && r['differentPixels'] == 0 &&
          r['sameInput'] == true && r['firstVisibleUs'] != null &&
          r['recipeSha256'] == rows.first['recipeSha256'] &&
          (r['mode'] != 'expandedLease' ||
              (worker['completed'] == 4 && worker['expandedLeases'] == 4 && worker['fallbacks'] == 0));
    });
    text.writeln(leaseVerified ? 'Two matched 4K pairs verified' : '4K comparison inconclusive');
    for (final g in groups) {
      text.writeln('${g["mode"]} · p99 / peak ${inkMs(g["gapP99Us"])} / ${inkMs(g["peakGapUs"])} ms · peak RSS ${g["peakRss"] ?? "unknown"} bytes');
    }
  }
  bool? masksVerified;
  if (rows.any((r) => r.containsKey('maskBatches'))) {
    final verified = rows.length == 9 && rows.every((r) =>
      r['phaseComplete'] == true && r['historyMatches'] == true &&
      r['differentPixels'] == 0 && r['sameInput'] == true &&
      r['recipeSha256'] == rows.first['recipeSha256'] &&
      (r['mode'] == 'baseline' || r['orderedWorker']?['completed'] == 8) &&
      (r['mode'] != 'maskBatch' || (r['maskBatches'] as List).any((n) => n != 0)));
    masksVerified = verified;
    text.writeln(verified ? 'Four matched mask pairs verified' : 'Mask comparison inconclusive');
    for (final g in groups) {
      text.writeln('${g["mode"]} · frame p99 / peak ${inkMs(g["gapP99Us"])} / ${inkMs(g["peakGapUs"])} ms · peak RSS ${g["peakRss"] ?? "unknown"} bytes');
    }
  }
  if (probes.isNotEmpty) {
    text.writeln(
      'P95 and worst completed lift / peak drain gap / next pen down / pan / two-stroke drain (ms)',
    );
    for (final g in groups) {
      text.writeln(
        '${g["mode"]}  ${inkMs(g["p95AfterLiftUs"])}…${inkMs(g["worstAfterLiftUs"])} / ${inkMs(g["drainPeakGapUs"])} / ${inkMs(g["nextDownUs"])} / ${inkMs(g["panDispatchUs"])} / ${inkMs(g["twoStrokeDebtUs"])}${g["interactionOK"] == false ? " · check failed" : ""}',
      );
    }
  }
  for (final row in rows.where((r) => r.containsKey('phases'))) {
    final p = row['phases'] as Map;
    final slow = p['slowestFrame'] as List?;
    text.writeln(
      '${row["brush"]} ${row["size"]} · ${row["mode"]} · ${row["contactsAccepted"]}/${row["contactsPlanned"] ?? 8} accepted · ${row["commitCount"]} commits · worst debt ${inkMs(p["peakDebtUs"])} ms · peak gap ${inkMs(row["peakGapUs"])} ms at ${inkMs(slow?[1])} ms · ${row["phaseComplete"] == true ? "complete" : "incomplete"}',
    );
  }
  text.write(
    'Sampled Flutter frames on a test canvas. Display latency is unmeasured.',
  );
  return {
    'summary': text.toString(),
    'headline': headline,
    if (leaseVerified != null) 'leaseVerified': leaseVerified,
    if (masksVerified != null) 'masksVerified': masksVerified,
    'groups': groups,
    'mismatches': mismatches,
    'queueFullTriggers': full,
    'incompatibleDowns': blocked,
    'interactionChecks': probes.length,
    'interactionIssues': issues,
    'timeouts': failed,
    'sustainedTimeouts': burstTimeouts,
    'noMark': blank,
    'errors': errors,
    'unmatched': missing,
  };
}

/// FrameTiming arrives in batches and may span several cases. Attribute only
/// reported frame IDs to their original trial, even after the next one starts.
class InkFrameLog {
  final _waiting = <int, (InkRow, int)>{};
  final _data = <InkRow, Map<int, FrameTiming>>{};
  void mark(int id, InkRow row, int number) {
    if (id < 0) return;
    if (_waiting.length >= 512) _waiting.remove(_waiting.keys.first);
    _waiting[id] = (row, number);
  }

  void receive(List<FrameTiming> timings) {
    for (final t in timings) {
      final owner = _waiting.remove(t.frameNumber);
      if (owner == null) continue;
      (_data[owner.$1] ??= {})[owner.$2] = t;
    }
  }

  InkRow metrics(InkRow row) {
    final data = _data[row];
    if (data == null) return {'timedFrames': 0};
    final builds = data.values.map((t) => t.buildDuration.inMicroseconds);
    final rasters = data.values.map((t) => t.rasterDuration.inMicroseconds);
    return {
      'timedFrames': data.length,
      if (row['phases']?['timeline'] != null) ...{
        'frameBuildRasterUs': [
          for (final e in data.entries.take(512))
            [e.key, e.value.buildDuration.inMicroseconds, e.value.rasterDuration.inMicroseconds],
        ],
        'omittedTimings': data.length > 512 ? data.length - 512 : 0,
      },
      if (row['phases'] != null) ...{
        'buildPeakFrame': data.entries
            .reduce(
              (a, b) => a.value.buildDuration >= b.value.buildDuration ? a : b,
            )
            .key,
        'rasterPeakFrame': data.entries
            .reduce(
              (a, b) =>
                  a.value.rasterDuration >= b.value.rasterDuration ? a : b,
            )
            .key,
      },
      'buildP95Us': percentile(builds),
      'buildPeakUs': percentile(builds, 1),
      'rasterP95Us': percentile(rasters),
      'rasterPeakUs': percentile(rasters, 1),
      'firstVisibleFrameRasterDurationUs':
          data[row['firstVisibleFrame']]?.rasterDuration.inMicroseconds,
    };
  }
}


/// Elapsed overlaps only. A worker can run concurrently with UI paint.
InkRow peakInkOverlap(InkRow row) {
  final phases = row['phases'] as Map;
  final frame = phases['slowestFrame'] as List?;
  if (frame == null) return {};
  final end = frame[1] as int, gap = frame[2] as int;
  int overlap(int start, int stop) =>
      (stop.clamp(end-gap, end) - start.clamp(end-gap, end)).toInt();
  final trace = phases['timeline'] as Map;
  final spans = trace['spansUs'] as Map;
  int total(String name) {
    final values = spans[name] as List? ?? const [];
    int sum = 0;
    for (int i = 0; i < values.length; i += 2) {
      final at = values[i] as int;
      sum += overlap(at, at + (values[i+1] as int));
    }
    return sum;
  }
  int raster = 0, apply = 0;
  for (final w in trace['workers'] as List) {
    raster += overlap(w[2], w[3]);
    apply += overlap(w[5], w[6]);
  }
  return {
    'frame': frame[0], 'gapUs': gap, 'workerRasterUs': raster,
    'workerApplyUs': apply, 'paperPaintUs': total('paperPaint'),
    'inputUs': total('input'), 'liftUs': total('lift'),
    'engineUs': total('engine'), 'syncImageUs': total('syncImage'),
    'omitted': trace['omitted'],
  };
}
