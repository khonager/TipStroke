import 'dart:collection';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show Offset;

import 'sketch.dart' show RevealPoint;

const _pageSize = 512;

class _Page {
  List<RevealPoint>? points = [];
  int start = 0, position = 0;
  bool protected = false;
}

/// FIFO for the exact raster cursor. The preview may read a recent suffix
/// without paging in or advancing any of the pending stroke.
class InkSampleQueue {
  InkSampleQueue({this.spill = false});

  final bool spill;
  final _pages = ListQueue<_Page>();
  _Spool? _spool;
  int _length = 0;
  int get length => _length;
  bool get isEmpty => _length == 0;
  bool get isNotEmpty => _length != 0;

  void add(RevealPoint sample) {
    final newPage = isEmpty || _pages.last.points!.length == _pageSize;
    if (newPage) _pages.add(_Page());
    _pages.last.points!.add(sample);
    _length++;
    if (spill && length > 4 * _pageSize && (newPage || _spool == null)) {
      // The head, two recent full pages and the growing tail stay readable.
      final page = _pages.elementAt(_pages.length - 4);
      (_spool ??= _Spool()).store(page);
    }
  }

  /// A suspended initial impression can put its continuation marker back.
  void prepend(RevealPoint sample) {
    _pages.addFirst(_Page()..points!.add(sample));
    _length++;
  }

  bool get ready => isEmpty || _pages.first.points != null;
  bool get failed => _spool?.readFailed == true;

  RevealPoint get first {
    if (!ready) {
      throw StateError(
        failed ? 'Ink page could not be read.' : 'Ink page is still loading.',
      );
    }
    final head = _pages.first;
    return head.points![head.start];
  }

  RevealPoint get last => _pages.last.points!.last;

  RevealPoint removeFirst() {
    final sample = first;
    final head = _pages.first;
    _length--;
    if (++head.start == head.points!.length) {
      _pages.removeFirst();
      if (isEmpty) {
        clear();
      } else {
        final next = _pages.first;
        // A write may still be in flight. It may never evict a page once
        // that page has become the head, even if the cursor advances again.
        next.protected = true;
        if (next.points == null) _spool!.load(next);
      }
    }
    return sample;
  }

  /// Only synchronous callers whose entire queue is in memory can use this.
  Iterable<RevealPoint> get resident sync* {
    if (_pages.any((p) => p.points == null)) {
      throw StateError(
        'Consume paged ink in order using ready and removeFirst.',
      );
    }
    for (final page in _pages) {
      yield* page.points!.skip(page.start);
    }
  }

  List<RevealPoint> preview(int limit) {
    final recent = <RevealPoint>[];
    for (int i = _pages.length - 1; i >= 0 && recent.length < limit; i--) {
      final page = _pages.elementAt(i);
      final points = page.points;
      if (points == null) break;
      for (
        int j = points.length - 1;
        j >= page.start && recent.length < limit;
        j--
      ) {
        recent.add(points[j]);
      }
    }
    return recent.reversed.toList(growable: false);
  }

  void clear() {
    _length = 0;
    _pages.clear();
    _spool?.close();
    _spool = null;
  }
}

/// One anonymous, seekable file per overloaded queue. Android and iOS allow
/// unlinking an open file. No point data is written until its name is gone.
/// Closing the handle or terminating the process frees the scratch storage.
class _Spool {
  static const _stride = 7 * 8;
  static const _bytes = _pageSize * _stride;
  RandomAccessFile? _handle;
  Future<void> _pending = Future.value();
  final _free = <int>[];
  int _end = 0;
  bool _closed = false, _noWrites = false, readFailed = false;

  Future<RandomAccessFile> _open() async {
    final directory = await Directory.systemTemp.createTemp('tipstroke-');
    final file = File('${directory.path}/queue');
    RandomAccessFile? handle;
    try {
      handle = await file.open(mode: FileMode.write);
      await file.delete();
      await directory.delete();
      return handle;
    } catch (_) {
      try {
        await handle?.close();
      } finally {
        await directory.delete(recursive: true);
      }
      rethrow;
    }
  }

  // Serialize all operations on the handle. Only sealed pages are eligible.
  void store(_Page page) {
    if (_noWrites || page.points!.length != _pageSize) return;
    _pending = _pending.then((_) async {
      if (_closed || _noWrites || page.protected) return;
      try {
        final file = _handle ??= await _open();
        if (_closed || page.protected) return;
        final bytes = ByteData(_bytes);
        int i = 0;
        for (final p in page.points!) {
          bytes.setFloat64(i, p.point.dx);
          bytes.setFloat64(i + 8, p.point.dy);
          bytes.setFloat64(i + 16, p.pressure);
          bytes.setFloat64(i + 24, p.tilt);
          bytes.setFloat64(i + 32, p.direction);
          bytes.setFloat64(i + 40, p.speed);
          bytes.setInt64(i + 48, p.micros);
          i += _stride;
        }
        if (_free.isEmpty) {
          page.position = _end;
          _end += _bytes;
        } else {
          page.position = _free.removeLast();
        }
        await file.setPosition(page.position);
        await file.writeFrom(bytes.buffer.asUint8List());
        if (page.protected) {
          _free.add(page.position);
        } else {
          page.points = null;
        }
      } catch (_) {
        // Low disk space or a host without anonymous temporary files.
        // Retain the original points and keep earlier pages readable.
        _noWrites = true;
      }
    });
  }

  Future<ByteData> _read(int position) async {
    final file = _handle!;
    await file.setPosition(position);
    final data = Uint8List(_bytes);
    for (int i = 0; i < data.length;) {
      final count = await file.readInto(data, i);
      if (count == 0) throw const FileSystemException('Incomplete ink page');
      i += count;
    }
    return ByteData.sublistView(data);
  }

  void load(_Page page) {
    _pending = _pending.then((_) async {
      if (_closed || readFailed || page.points != null) return;
      for (int attempt = 0; attempt < 2 && !_closed; attempt++) {
        try {
          // A partial or interrupted read must restart at the page boundary.
          final bytes = await _read(page.position);
          if (_closed) return;
          page.points = [
            for (int i = 0; i < _bytes; i += _stride)
              (
                point: Offset(bytes.getFloat64(i), bytes.getFloat64(i + 8)),
                pressure: bytes.getFloat64(i + 16),
                tilt: bytes.getFloat64(i + 24),
                direction: bytes.getFloat64(i + 32),
                speed: bytes.getFloat64(i + 40),
                micros: bytes.getInt64(i + 48),
              ),
          ];
          _free.add(page.position);
          return;
        } catch (_) {
          // Signal failure to the scheduler only after the second attempt.
          if (attempt == 1 && !_closed) readFailed = true;
        }
      }
    });
  }

  void close() {
    _closed = true;
    _pending.then((_) async {
      await _handle?.close();
    }).ignore();
  }
}
