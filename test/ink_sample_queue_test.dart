import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/ink_sample_queue.dart';
import 'package:ink_lab/sketch.dart' show RevealPoint;

// A one-page scratch file. Simulate a partial read followed by an I/O
// error, so a successful retry must seek back to the beginning.
class _InterruptedPage implements File, RandomAccessFile {
  _InterruptedPage(this.failures);
  final int failures;
  int reads = 0, offset = 0;
  late List<int> data;
  bool closed = false;

  @override
  Future<RandomAccessFile> open({FileMode mode = FileMode.read}) async => this;
  @override
  Future<FileSystemEntity> delete({bool recursive = false}) async => this;
  @override
  Future<RandomAccessFile> setPosition(int position) async {
    offset = position;
    return this;
  }

  @override
  Future<RandomAccessFile> writeFrom(
    List<int> buffer, [
    int start = 0,
    int? end,
  ]) async {
    data = buffer.sublist(start, end);
    return this;
  }

  @override
  Future<int> readInto(List<int> buffer, [int start = 0, int? end]) async {
    if (offset != 0) throw const FileSystemException('Interrupted');
    final n = ++reads <= failures ? 7 : data.length;
    buffer.setRange(start, start + n, data);
    offset += n;
    return n;
  }

  @override
  Future<void> close() async {
    closed = true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

RevealPoint _point(int i) => (
  point: Offset(i / 7, -i / 17),
  pressure: .1 + i % 8 / 11,
  tilt: i / 9371,
  direction: -i / 211,
  speed: i * 17.3,
  // Storing the timestamp in a double would change odd values.
  micros: (1 << 54) + i,
);

void _add(InkSampleQueue queue, int start, int end) {
  for (int i = start; i < end; i++) {
    queue.add(_point(i));
  }
}

Future<void> _until(bool Function() condition) async {
  for (int i = 0; i < 500; i++) {
    if (condition()) return;
    await Future<void>.delayed(const Duration(milliseconds: 4));
  }
  fail('Pending ink I/O did not complete');
}

void main() {
  for (final failures in [1, 2]) {
    test('read retries once after $failures interrupted attempts', () async {
      final file = _InterruptedPage(failures);
      await IOOverrides.runZoned(() async {
        final queue = InkSampleQueue(spill: true);
        _add(queue, 0, 2049);
        await _until(() => queue.preview(2049).length < 2049);
        for (var i = 0; i < 512; i++) {
          queue.removeFirst();
        }
        expect(queue.ready, isFalse);
        expect(queue.failed, isFalse);
        await _until(() => queue.ready || queue.failed);
        expect(file.reads, 2);
        expect(queue.failed, failures == 2);
        expect(queue.ready, failures == 1);
        expect(queue.length, 2049 - 512);
        if (failures == 1) {
          expect(queue.removeFirst(), _point(512));
        } else {
          expect(() => queue.first, throwsStateError);
          expect(queue.last, _point(2048));
        }
        queue.clear();
        expect(queue.failed, isFalse);
        await _until(() => file.closed);
      }, createFile: (_) => file);
    });
  }

  test('default queue remains synchronous and previews only pending input', () {
    final queue = InkSampleQueue();
    _add(queue, 0, 3001);
    queue.prepend(_point(-1));
    expect(queue.removeFirst(), _point(-1));
    expect(queue.removeFirst(), _point(0));
    expect(queue.length, 3000);
    expect(queue.ready, isTrue);
    expect(queue.first, _point(1));
    expect(queue.last, _point(3000));
    expect(queue.preview(0), isEmpty);
    expect(queue.preview(2), [_point(2999), _point(3000)]);
    expect(queue.resident, List.generate(3000, (i) => _point(i + 1)));
    queue.clear();
    expect(queue.preview(100), isEmpty);
    expect(queue.isEmpty, isTrue);
  });

  test(
    'paging leaves no named files and preserves every sample in FIFO order',
    () async {
      final temp = await Directory.systemTemp.createTemp('ink-pages-test-');
      addTearDown(() => temp.delete(recursive: true));
      await IOOverrides.runZoned(() async {
        final queue = InkSampleQueue(spill: true);
        addTearDown(queue.clear);
        _add(queue, 0, 4097);
        expect(queue.first, _point(0));
        expect(queue.length, 4097);
        // The first 512 and newest 1025 remain, five full pages have spilled.
        await _until(() => queue.preview(1026).length == 1025);
        expect(await temp.list().toList(), isEmpty);
        expect(queue.first, _point(0));
        expect(queue.last, _point(4096));
        expect(queue.preview(3), [_point(4094), _point(4095), _point(4096)]);
        expect(() => queue.resident.toList(), throwsStateError);
        queue.prepend(_point(-1));
        expect(queue.removeFirst(), _point(-1));
        int stalls = 0;
        for (int i = 0; i < 6003; i++) {
          if (!queue.ready) {
            stalls++;
            expect(() => queue.first, throwsStateError);
            await _until(() => queue.ready);
          }
          if (i == 600) _add(queue, 4097, 6003);
          expect(queue.removeFirst(), _point(i), reason: 'sample $i');
        }
        expect(stalls, greaterThanOrEqualTo(5));
        expect(queue.isEmpty, isTrue);
        expect(await temp.list().toList(), isEmpty);
      }, getSystemTempDirectory: () => temp);
    },
  );

  test(
    'clear while reading or writing cannot resurrect cancelled ink',
    () async {
      final queue = InkSampleQueue(spill: true);
      _add(queue, 0, 2049);
      await _until(() => queue.preview(2049).length < 2049);
      for (var i = 0; i < 512; i++) {
        queue.removeFirst();
      }
      expect(queue.ready, isFalse);
      queue.clear();
      _add(queue, 0, 3073);
      queue.clear();
      queue.add(_point(10000));
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(queue.length, 1);
      expect(queue.removeFirst(), _point(10000));
      expect(queue.isEmpty, isTrue);
    },
  );

  test(
    'unavailable scratch storage retains full precision in memory',
    () async {
      int attempts = 0;
      await IOOverrides.runZoned(
        () async {
          final queue = InkSampleQueue(spill: true);
          _add(queue, 0, 2048);
          await Future<void>.delayed(Duration.zero);
          expect(attempts, 0);
          _add(queue, 2048, 5000);
          await _until(() => attempts > 0);
          expect(attempts, 1);
          expect(queue.resident, List.generate(5000, _point));
          queue.clear();
        },
        getSystemTempDirectory: () {
          attempts++;
          throw const FileSystemException('Temporary space unavailable');
        },
      );
    },
  );
}
