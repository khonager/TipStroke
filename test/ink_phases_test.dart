import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/ink_phases.dart';

void main() {
  test('timeline bounds spans, retains input and rejects invalid worker clocks', () {
    expect(InkPhases(Stopwatch()).trace, isNull);
    final trace = InkTimeline()..originUs = 100;
    for (int i = 0; i < InkTimeline.capacity; i++) {
      trace.add('syncImage', i, 1);
    }
    for (int i = 0; i < 248; i++) {
      trace.add('input', i, 1);
    }
    trace.job([100, 101, 102, 103, 104, 105, 106]);
    trace.job([99, 101, 102, 103, 104, 105, 106]);
    trace.job([100, 101, 102, 103, 102, 105, 106]);
    final data = trace.report();
    expect(data['omitted'], 250);
    expect(data['spansUs']['input'], hasLength(496));
    expect(data['workers'], [[0, 1, 2, 3, 4, 5, 6]]);
  });

  test('phase samples stay bounded and preserve a late maximum', () {
    final clock = Stopwatch()..start();
    final trace = InkPhases(clock);
    for (int i = 1; i <= 4; i++) trace.idleFrame(i * 1000);
    trace.frame(
      at: 800,
      committed: 0,
      lastCommit: null,
      pending: 0,
      waiting: 0,
      painted: 0,
      engine: 0,
      workerRaster: 0,
      handoffs: 0,
    );
    for (int i = 0; i < 8; i++) {
      trace.lifts.add(1000 + 100 * i);
      trace.worker(1, 2, 3, 4);
    }
    int now = 2000;
    for (int i = 1; i <= 2300; i++) {
      trace.cost('packet', i);
      now += i == 529 ? 98765 : 1;
      trace.frame(
        at: now,
        committed: now >= 2500 ? 8 : 3,
        lastCommit: now >= 2500 ? 2500 : 2000,
        pending: 0,
        waiting: 0,
        painted: 0,
        engine: 0,
        workerRaster: 0,
        handoffs: 0,
      );
      trace.imageReady(trace.request(i % 5), synchronous: i.isOdd);
    }
    final result = jsonDecode(
      jsonEncode(trace.report([for (int i = 0; i < 8; i++) 1800 + i * 100])),
    );
    expect(result['frames'], hasLength(512));
    expect(result['omittedFrames'], 1789);
    expect(result['slowestFrame'][2], 98765);
    expect(result['peakDebtUs'], 800);
    expect(result['costs']['packet']['p95Samples'], 2048);
    expect(result['costs']['packet']['peakUs'], 2300);
    expect(result['gaps']['idle']['p95Us'], 4000);
    expect(result['gaps']['idle']['sumUs'], 10000);
    expect(result['imagesReady'], 2300);
    expect(result['repeatTileRequests'], 2295);
    expect(result['gaps']['settle']['peakUs'], 98765);
    expect(result['gaps']['drain']['count'], greaterThan(0));
  });
}
