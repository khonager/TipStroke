import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:ffmpeg_kit_flutter_new_min/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new_min/session.dart';
import 'package:ffmpeg_kit_flutter_new_min/ffprobe_kit.dart';
import 'package:just_audio/just_audio.dart';

import 'sketch.dart';

Future<String> _run(List<String> args, {bool probe = false}) async {
  final command = ['-v', 'error', ...args];
  if (Platform.isLinux) {
    final r = await Process.run(probe ? 'ffprobe' : 'ffmpeg', command);
    if (r.exitCode != 0)
      throw FormatException('Could not decode sound. ${r.stderr}');
    return r.stdout as String;
  }
  final done = Completer<Session>();
  if (probe) {
    await FFprobeKit.executeWithArgumentsAsync(command, done.complete);
  } else {
    await FFmpegKit.executeWithArgumentsAsync(command, done.complete);
  }
  final session = await done.future;
  if ((await session.getReturnCode())?.getValue() != 0)
    throw const FormatException('Could not process this audio format.');
  return await session.getOutput() ?? '';
}

List<String> _input(File file) => [
  '-protocol_whitelist',
  'file',
  '-i',
  file.absolute.path,
];

Future<int?> audioDuration(File file) async {
  final value = await _run([
    '-select_streams',
    'a:0',
    '-show_entries',
    'stream=index:format=duration',
    '-of',
    'default=nw=1',
    ..._input(file),
  ], probe: true);
  if (!value.contains('index=')) return null;
  final seconds = double.tryParse(
    RegExp(r'duration=([0-9.]+)').firstMatch(value)?.group(1) ?? '',
  );
  return seconds == null ? 0 : (seconds * 1000000).round();
}

typedef AudioSourceClip = ({File file, TimedClip sound});

List<AudioSourceClip> audioSources(Sketch doc, [Directory? project]) {
  final root = project ?? doc.videoDirectory;
  final video = doc.videoEdit;
  final clips = [
    ...doc.sounds,
    if (video != null)
      for (final (i, c) in video.clips.indexed)
        if (video.assets[c.assetId]!.kind == 'video' &&
            !c.overlayHidden &&
            !c.mix.muted &&
            c.mix.volume > 0)
          TimedClip(video.assets[c.assetId]!, c, video.startUs(i)),
  ];
  return [
    for (final s in clips)
      if (!s.clip.mix.muted &&
          s.clip.mix.volume > 0 &&
          (root != null ||
              doc.pendingVideoSources.containsKey(s.asset.fileName)))
        (
          sound: s,
          file:
              doc.pendingVideoSources[s.asset.fileName] ??
              File('${root!.path}/media/${s.asset.fileName}'),
        ),
  ];
}

String _seconds(int us) => (us / 1000000).toStringAsFixed(6);

/// The same non-destructive edit graph drives the preview and MP4 mix.
Future<bool> renderSound(
  List<AudioSourceClip> tracks,
  File output, {
  int? endUs,
  bool pingPong = false,
}) async {
  final args = <String>[], filters = <String>[], labels = <String>[];
  final silent = <String>{}, checked = <String>{};
  for (final entry in tracks) {
    final s = entry.sound, c = s.clip, m = c.mix, file = entry.file;
    if (endUs != null && s.start >= endUs) continue;
    if (s.asset.kind == 'video') {
      if (checked.add(file.path) && await audioDuration(file) == null)
        silent.add(file.path);
      if (silent.contains(file.path)) continue;
    }
    final start = m.reverse
        ? c.sourceAt(s.asset, c.durationUs - 1)
        : c.sourceAt(s.asset, 0);
    final duration = c.durationUs / 1000000;
    final n = labels.length;
    args.addAll([
      '-ss',
      _seconds(start),
      '-t',
      _seconds((c.durationUs * m.speed).round()),
      ..._input(file),
    ]);
    final chain = [
      'aresample=44100',
      'asetpts=PTS-STARTPTS',
      if (m.reverse) 'areverse',
      if (m.speed != 1) 'atempo=${m.speed}',
      'volume=${m.volume}',
      if (m.fadeIn > 0) 'afade=t=in:d=${math.min(duration, m.fadeIn)}',
      if (m.fadeOut > 0)
        'afade=t=out:st=${math.max(0, duration - m.fadeOut)}:d=${math.min(duration, m.fadeOut)}',
      'atrim=duration=$duration',
      'adelay=${(s.start * 44100 / 1000000).round()}S:all=1',
    ];
    filters.add('[$n:a:0]${chain.join(",")}[a$n]');
    labels.add('[a$n]');
  }
  if (labels.isEmpty) return false;
  filters.add(
    '${labels.join()}amix=inputs=${labels.length}:normalize=0:duration=longest${endUs == null ? "" : ",apad,atrim=duration=${_seconds(endUs)}"}[mix]',
  );
  if (pingPong)
    filters.add(
      '[mix]asplit=2[f][r];[r]areverse[back];[f][back]concat=n=2:v=0:a=1[out]',
    );
  await _run([
    '-y',
    ...args,
    '-filter_complex',
    filters.join(';'),
    '-map',
    pingPong ? '[out]' : '[mix]',
    '-ac',
    '2',
    '-c:a',
    'aac',
    '-b:a',
    '160k',
    output.path,
  ]);
  return true;
}

Future<void> addSoundToMovie(
  File movie,
  List<AudioSourceClip> sources,
  int endUs,
  bool pingPong,
) async {
  if (sources.isEmpty) return;
  final dir = await movie.parent.createTemp('mix-');
  try {
    final audio = File('${dir.path}/mix.m4a');
    if (!await renderSound(sources, audio, endUs: endUs, pingPong: pingPong))
      return;
    final out = File('${dir.path}/movie.mp4');
    await _run([
      ..._input(movie),
      ..._input(audio),
      '-map',
      '0:v',
      '-map',
      '1:a',
      '-c',
      'copy',
      '-shortest',
      '-movflags',
      '+faststart',
      out.path,
    ]);
    await out.rename(movie.path);
  } finally {
    await dir.delete(recursive: true);
  }
}

Future<Uint8List> waveform(File file, int durationUs) async {
  final dir = await Directory.systemTemp.createTemp('peaks-');
  try {
    final out = File('${dir.path}/levels');
    // Reduce to one peak per block in the native decoder.
    final block = (durationUs * 8000 / 1000000 / 1024).ceil().clamp(1, 65536);
    await _run([
      ..._input(file),
      '-vn',
      '-af',
      'aresample=8000,aformat=channel_layouts=mono,asetnsamples=n=$block,astats=metadata=1:reset=1,ametadata=mode=print:key=lavfi.astats.Overall.Peak_level:file=${out.path}',
      '-f',
      'null',
      '-',
    ]);
    final levels = <int>[];
    for (final line in await out.readAsLines()) {
      if (line.contains('Peak_level=')) {
        final db = double.tryParse(line.split('=').last) ?? -120;
        levels.add((255 * math.pow(10, db / 40)).round().clamp(0, 255));
      }
    }
    return Uint8List.fromList(levels);
  } finally {
    await dir.delete(recursive: true);
  }
}

class TimelineSound {
  TimelineSound(this.report);
  final void Function(Object) report;
  AudioPlayer? _player;
  Process? _desktop;
  Directory? _dir;
  Object? _identity;
  int _revision = 0;
  bool _closed = false, _active = false, _busy = false;
  int _time = 0, _request = 0, _lastSeek = -1000000;
  Timer? _snippet, _debounce;
  final _clock = Stopwatch()..start();

  void prepare(Sketch doc) {
    final ping = doc.playbackMode == PlaybackMode.pingPong;
    final end =
        doc.videoEdit?.durationUs ??
        (doc.totalTicks * 1000000 / doc.fps).ceil();
    final key = (
      doc.sounds,
      doc.videoEdit,
      doc.videoDirectory?.path,
      ping ? end : null,
    );
    if (_identity == key || _closed) return;
    _identity = key;
    final revision = ++_revision;
    _debounce?.cancel();
    _clear();
    final tracks = audioSources(doc);
    if (tracks.isEmpty) return;
    _debounce = Timer(const Duration(milliseconds: 100), () async {
      Directory? dir;
      AudioPlayer? player;
      try {
        dir = await Directory.systemTemp.createTemp('tipstroke-preview-');
        final file = File('${dir.path}/mix.m4a');
        if (!await renderSound(
              tracks,
              file,
              endUs: ping ? end : null,
              pingPong: ping,
            ) ||
            _closed ||
            _revision != revision)
          return;
        if (!Platform.isLinux) {
          player = AudioPlayer();
          await player.setFilePath(file.path);
        }
        if (_closed || _revision != revision) return;
        _player = player;
        _dir = dir;
        player = null;
        dir = null;
        if (_active) _seek();
      } catch (e) {
        if (!_closed && _revision == revision) report(e);
      } finally {
        await player?.dispose();
        await dir?.delete(recursive: true);
      }
    });
  }

  void follow(int us, {bool scrub = false}) {
    final previous = _time;
    _time = us;
    final player = _player;
    final start = !_active;
    _active = true;
    _snippet?.cancel();
    if (scrub) _snippet = Timer(const Duration(milliseconds: 140), stop);
    if (Platform.isLinux && _dir != null) {
      if (start ||
          us < previous && previous - us > 60000 ||
          scrub && _clock.elapsedMicroseconds - _lastSeek > 80000)
        _seek();
      return;
    }
    if (player == null) return;
    if (us >= (player.duration?.inMicroseconds ?? 0)) {
      if (player.playing) player.pause();
      return;
    }
    final drift = (us - player.position.inMicroseconds).abs();
    if (start ||
        us < previous && previous - us > 60000 ||
        (_clock.elapsedMicroseconds - _lastSeek > (scrub ? 65000 : 160000) &&
            (scrub || drift > 120000 || !player.playing)))
      _seek();
  }

  Future<void> _seek() async {
    final player = _player;
    if (_busy || player == null && (!Platform.isLinux || _dir == null)) return;
    _busy = true;
    final request = ++_request;
    _lastSeek = _clock.elapsedMicroseconds;
    try {
      if (player == null) {
        _desktop?.kill();
        final proc = await Process.start('ffplay', [
          '-v',
          'quiet',
          '-autoexit',
          '-nodisp',
          '-ss',
          _seconds(_time),
          '${_dir!.path}/mix.m4a',
        ]);
        if (request != _request || !_active) {
          proc.kill();
        } else {
          _desktop = proc;
        }
        return;
      }
      await player.seek(Duration(microseconds: _time));
      if (request == _request && _active && !player.playing)
        unawaited(player.play().catchError(report));
    } catch (e) {
      if (!_closed && player == _player) report(e);
    } finally {
      _busy = false;
    }
  }

  void stop() {
    _active = false;
    _request++;
    _snippet?.cancel();
    _desktop?.kill();
    _desktop = null;
    _player?.pause();
  }

  Future<void> _clear() async {
    _desktop?.kill();
    _desktop = null;
    final p = _player, d = _dir;
    _player = null;
    _dir = null;
    _request++;
    await p?.dispose();
    if (d != null && await d.exists()) await d.delete(recursive: true);
  }

  void dispose() {
    _closed = true;
    stop();
    _debounce?.cancel();
    _clear();
  }
}
