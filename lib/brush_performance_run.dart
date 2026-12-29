import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'brush_catalog.dart';
import 'brush_performance.dart';

typedef BrushMeasurement = Future<BrushTiming> Function(BrushTrial trial);

Future<BrushTiming> measureTipInWorker(BrushTrial trial) =>
    compute(measureBrush, trial, debugLabel: 'Tip performance');

// Keep a single batch across the editor, Studio, and gallery. Two concurrent
// stress tests would contend for the same CPU and invalidate both reports.
final tipTest = ValueNotifier<BrushPerformanceRun?>(null);

MethodChannel? get tipTestHost =>
    !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.iOS)
    ? const MethodChannel('dev.tipstroke/brush-test')
    : null;

class BrushPerformanceRun extends ChangeNotifier with WidgetsBindingObserver {
  BrushPerformanceRun(
    List<BrushProbe> probes,
    this.scope, {
    this.measure = measureTipInWorker,
    this.host,
  }) : probes = [
         for (final p in probes)
           if (p.brush case final b?)
             BrushProbe.library(
               LibraryBrush.fromPackage(b.package()),
               pixel: p.pixel,
               title: p.name,
             )
           else
             p,
       ];

  final List<BrushProbe> probes;
  final String scope;
  final BrushMeasurement measure;
  final MethodChannel? host;
  final results = <BrushProbe, Map<int, BrushTiming?>>{};
  late final total = probes.fold<int>(0, (n, p) => n + p.sizes.length);
  int completed = 0;
  String testing = '';
  bool finished = false, stopped = false, limited = false;
  bool ranOffscreen = false;
  Future<void>? _task;
  Completer<void>? _resume;
  int _suspensions = 0;
  bool get paused => _resume != null;
  bool get active => !finished;
  String get label =>
      active ? 'Tip test · $completed/$total' : 'View test report';

  void stop() {
    if (finished || stopped) return;
    stopped = true;
    _unpause();
    notifyListeners();
  }

  void _unpause() {
    _resume?.complete();
    _resume = null;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (finished || stopped) return;
    if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused) {
      ranOffscreen = true;
      if (limited && !paused) {
        _suspensions++;
        _resume = Completer<void>();
      }
    } else if (state == AppLifecycleState.resumed) {
      _unpause();
    }
    notifyListeners();
  }

  Future<void> start() => _task ??= _run();

  Future<void> _run() async {
    final binding = WidgetsBinding.instance;
    binding.addObserver(this);
    final channel = host;
    var acquired = false;
    try {
      if (channel != null) {
        channel.setMethodCallHandler((call) async {
          if (call.method == 'stop') stop();
          if (call.method == 'suspend') {
            // The expiry message itself can be queued until the app resumes.
            // Invalidate the in-flight trial even if Flutter is visible again.
            limited = true;
            ranOffscreen = true;
            _suspensions++;
            if (binding.lifecycleState == AppLifecycleState.hidden ||
                binding.lifecycleState == AppLifecycleState.paused) {
              _resume ??= Completer<void>();
            }
            notifyListeners();
          }
        });
        try {
          acquired = await channel.invokeMethod<bool>('start', total) == true;
        } on MissingPluginException {
          // A test host or an older embedding may have no background adapter.
        } on PlatformException catch (error) {
          debugPrint('Tip test will pause outside the app: $error');
        }
        limited = limited || !acquired;
        if (binding.lifecycleState case final state?) {
          didChangeAppLifecycleState(state);
        }
      }
      for (final probe in probes) {
        for (final diameter in probe.sizes) {
          while (!stopped) {
            if (_resume case final resume?) await resume.future;
            if (stopped) break;
            final generation = _suspensions;
            testing = '${probe.name} · $diameter px';
            notifyListeners();
            BrushTiming? result;
            try {
              result = await measure((probe: probe, diameter: diameter));
            } catch (error) {
              debugPrint(
                'Tip test failed for ${probe.id} at $diameter px — $error',
              );
            }
            if (stopped) break;
            // Do not charge a suspended process's wall time to the brush.
            if (generation != _suspensions) continue;
            (results[probe] ??= {})[diameter] = result;
            completed++;
            if (acquired) {
              try {
                await channel!.invokeMethod<void>('progress', completed);
              } on MissingPluginException {
                acquired = false;
                limited = true;
                if (binding.lifecycleState case final state?) {
                  didChangeAppLifecycleState(state);
                }
              } on PlatformException catch (error) {
                debugPrint('Tip test progress unavailable: $error');
              }
            }
            break;
          }
          if (stopped) return;
        }
      }
    } finally {
      binding.removeObserver(this);
      _unpause();
      if (acquired) {
        try {
          await channel!.invokeMethod<void>(
            'finish',
            !stopped && completed == total,
          );
        } on MissingPluginException {
          // The host already detached and released its task.
        } on PlatformException catch (error) {
          debugPrint('Tip test background release failed: $error');
        }
      }
      channel?.setMethodCallHandler(null);
      finished = true;
      notifyListeners();
    }
  }
}
