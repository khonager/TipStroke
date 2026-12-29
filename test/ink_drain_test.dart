import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/ink_cases.dart';
import 'package:ink_lab/ink_metrics.dart';
import 'package:ink_lab/ink_mode.dart';
import 'package:ink_lab/processing_trail.dart';
import 'package:ink_lab/sketch.dart';

void main() {
  test('spare time respects refresh rate, previous work and minimum slice', () {
    expect(ProcessingTrail.spareBudget(8000, 8000), 4000);
    expect(ProcessingTrail.spareBudget(8000, 10600), 1400);
    expect(ProcessingTrail.spareBudget(8000, 11200), 0);
    expect(ProcessingTrail.spareBudget(8000, 19000), 0);
    expect(ProcessingTrail.spareBudget(4100, 4600), 1550);
    expect(ProcessingTrail.spareBudget(4100, 9300), 0);
    expect(ProcessingTrail.spareBudget(0, 0), 0);
  });

  testWidgets(
    'lift-only spare work yields to input and preserves wet dual pixels',
    (t) async {
      final job = inkCases(
        [],
        stress: false,
      ).firstWhere((j) => j.id == 'burst-65536');
      final ref = InkReference();
      for (final (mode, interactive) in [
        (InkMode.baseline, false),
        (InkMode.viewport, true),
        (InkMode.viewport, false),
      ]) {
        final d = InkTestSketch(job, mode);
        final trail = ProcessingTrail(() {});
        final first = job.points.first;
        trail.contact(
          d,
          first,
          (limit) => d.start(
            first.point,
            first.pressure,
            first.tilt,
            first.direction,
            deadline: limit,
          ),
        );
        for (final p in job.points.skip(1)) {
          trail.add(d, p);
        }
        if (trail.pending) {
          trail.release(d.finish);
        } else {
          d.finish();
        }
        int frames = 0;
        while (trail.pending && frames < 400) {
          if (interactive) trail.noteInteraction();
          await t.pump(const Duration(milliseconds: 16));
          frames++;
        }
        expect(d.wetStroke, false);
        expect(d.undoCount, 1);
        final compared = ref.compare(d);
        expect(compared['differentPixels'], 0);
        expect(compared['sameInput'], true);
        if (mode != InkMode.viewport || interactive)
          expect(trail.spareSlices, 0);
        // A busy machine may legitimately have no spare time.
        expect(trail.spareSlices, lessThanOrEqualTo(frames));
        expect(trail.peakSpareMicros, lessThanOrEqualTo(trail.spareMicros));
        print(
          'Drain ${mode.name} interactive=$interactive frames=$frames extra turns=${trail.spareSlices} extra us=${trail.spareMicros}',
        );
        await t.pump();
        expect(d.undoCount, 1);
      }
    },
  );
}
