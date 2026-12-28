import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';

typedef InkProgressState = ({int completed, int total});

/// Counts whole strokes. No pixel sampling or timer-driven estimates.
class InkProgress extends ValueNotifier<InkProgressState?> {
  InkProgress() : super(null);

  Timer? _delay;
  int _completed = 0, _remaining = 0;
  int _epoch = 0;
  bool _disposed = false;

  /// Total currently waiting, including the contact being painted.
  void pending(int pendingContacts) {
    if (_disposed) return;
    if (pendingContacts <= 0) {
      clear();
      return;
    }
    if (_remaining == pendingContacts) return;
    _remaining = pendingContacts;
    _update();
  }

  /// One stroke has just finished. The count excludes that stroke.
  void committed(int remainingContacts) {
    if (_disposed) return;
    if (remainingContacts <= 0) {
      clear();
      return;
    }
    _completed++;
    _remaining = remainingContacts;
    _update();
  }

  void _update() {
    if (value != null) {
      _publish();
    } else {
      _delay ??= Timer(const Duration(milliseconds: 220), _publish);
    }
  }

  void _publish() {
    _delay = null;
    _show((completed: _completed, total: _completed + _remaining));
  }

  // Replacing a document or unmounting its paper can clear the queue while
  // the header is building. Never let a stale callback hide a newer batch.
  void _show(InkProgressState? next) {
    final epoch = ++_epoch;
    if (value == next) return;
    if (hasListeners &&
        SchedulerBinding.instance.schedulerPhase ==
            SchedulerPhase.persistentCallbacks) {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (!_disposed && epoch == _epoch) value = next;
      });
    } else {
      value = next;
    }
  }

  void clear() {
    if (_disposed) return;
    _delay?.cancel();
    _delay = null;
    _completed = _remaining = 0;
    _show(null);
  }

  @override
  void dispose() {
    _disposed = true;
    _delay?.cancel();
    super.dispose();
  }
}
