import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:video_player/video_player.dart';
import 'sketch.dart';
import 'video_renderer.dart';

/// One muted native texture follows the current timeline. Exact compositing
/// remains available for transitions, editing, export, and unsupported media.
class ClipPlayback extends ChangeNotifier {
  VideoPlayerController? _player;
  ({String path, String clip})? _source;
  ClipPose _pose = const ClipPose();
  int _requestedUs = 0;
  bool _ready = false, _seeking = false, _needsSeek = false, _disposed = false;
  final _clock = Stopwatch()..start();
  int _lastSyncMs = 0;
  VideoPlayerController? get active => _ready ? _player : null;
  ClipPose? get activePose => _ready ? _pose : null;

  double _speed = 1;
  bool _playing = false;
  bool get playing => _playing;

  void sync(Sketch doc, {required bool playing}) {
    _playing = playing;
    final edit = doc.videoEdit, project = doc.videoDirectory;
    if (!playing ||
        edit == null ||
        edit.hasPaintLayerPlacement ||
        project == null ||
        doc.liveRecording ||
        doc.playbackMode == PlaybackMode.pingPong ||
        doc.displayNeedsBackgroundInTiles ||
        !(Platform.isAndroid || Platform.isIOS || Platform.isMacOS)) {
      _replace(null);
      return;
    }
    final samples = edit.samples(doc.videoPositionUs);
    if (samples.length != 1) {
      _replace(null);
      return;
    }
    final sample = samples.single,
        clip = sample.clip,
        asset = edit.assets[clip.assetId]!;
    if (asset.kind != 'video' || clip.mix.reverse || clip.mix.speed != 1) {
      _replace(null);
      return;
    }
    final previousUs = _requestedUs;
    _requestedUs = (clip.sourceInUs + sample.localUs).clamp(
      0,
      asset.durationUs - 1,
    );
    final file =
        doc.pendingVideoSources[asset.fileName] ??
        File('${project.path}/media/${asset.fileName}');
    _pose = clip.poseAt(sample.localUs);
    final source = (path: file.path, clip: clip.id);
    if (_source != source || _speed != doc.guides.speed) {
      if (_speed != doc.guides.speed) _replace(null);
      _speed = doc.guides.speed;
      _replace(source);
      final player = VideoPlayerController.file(
        file,
        videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
      );
      _player = player;
      unawaited(_open(player));
      return;
    }
    final player = active;
    _needsSeek = _needsSeek || _requestedUs < previousUs;
    if (player == null ||
        _seeking ||
        (!_needsSeek && _clock.elapsedMilliseconds - _lastSyncMs < 350))
      return;
    // The timer is the document clock. A discontinuity, stall, or resumed app
    // can require one seek; normal display ticks never enqueue decoder seeks.
    if (_needsSeek || (_requestedUs - player.value.position.inMicroseconds).abs() > 350000) {
      _needsSeek = false;
      _seeking = true;
      _lastSyncMs = _clock.elapsedMilliseconds;
      unawaited(_resync(player));
    }
  }

  Future<void> _open(VideoPlayerController player) async {
    try {
      await player.initialize();
      if (!identical(_player, player)) return;
      await player.setVolume(0);
      if (_speed != 1 && identical(_player, player)) await player.setPlaybackSpeed(_speed);
      if (!identical(_player, player)) return;
      await player.seekTo(Duration(microseconds: _requestedUs));
      if (!identical(_player, player)) return;
      await player.play();
      if (!identical(_player, player)) return;
      player.addListener(_checkPlayer);
      _lastSyncMs = _clock.elapsedMilliseconds;
      _ready = true;
      notifyListeners();
    } catch (_) {
      if (identical(_player, player)) _failed();
    }
  }

  Future<void> _resync(VideoPlayerController player) async {
    try {
      await player.seekTo(Duration(microseconds: _requestedUs));
      if (identical(_player, player) && !player.value.isPlaying)
        await player.play();
    } catch (_) {
      if (identical(_player, player)) _failed();
    } finally {
      if (identical(_player, player)) _seeking = false;
    }
  }

  void _checkPlayer() {
    if (_player?.value.hasError == true) _failed();
  }

  void _failed() {
    final source = _source;
    _replace(null);
    _source = source; // Retry on a new clip or play session.
    if (!_disposed) notifyListeners();
  }

  void _replace(({String path, String clip})? source) {
    if (_source == source) return;
    _source = source;
    final previous = _player;
    _player = null;
    _ready = false;
    _seeking = false;
    _needsSeek = false;
    if (previous != null) {
      previous.removeListener(_checkPlayer);
      unawaited(previous.dispose().catchError((Object _) {}));
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _replace(null);
    super.dispose();
  }
}

/// Fitted source pixels use the same normalized pose as the exact compositor.
class ClipTexture extends StatelessWidget {
  const ClipTexture({super.key, required this.player, required this.pose});
  final VideoPlayerController player;
  final ClipPose pose;
  @override
  Widget build(BuildContext context) => ClipRect(
    child: LayoutBuilder(
      builder: (_, box) {
        final frame = player.value.size;
        if (frame.isEmpty) return const SizedBox.shrink();
        final placement = clipPlacement(pose, 1, box.biggest, frame);
        final w = frame.width * placement.scale,
            h = frame.height * placement.scale;
        return Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned(
              left: placement.center.dx - w / 2,
              top: placement.center.dy - h / 2,
              width: w,
              height: h,
              child: Transform.rotate(
                angle: placement.radians,
                child: Opacity(
                  opacity: placement.alpha / 255,
                  child: VideoPlayer(player),
                ),
              ),
            ),
          ],
        );
      },
    ),
  );
}
