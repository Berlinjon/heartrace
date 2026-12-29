import 'dart:async';

import 'package:heartrace/core/audio/audio_engine.dart';
import 'package:heartrace/core/audio/audio_models.dart';

/// 供单元测试与 Widget 测试使用的内存假音频引擎。
class FakeAudioEngine implements AudioEngine {
  FakeAudioEngine({this.trackDuration = const Duration(minutes: 2)});

  final Duration trackDuration;
  final _positionController = StreamController<Duration>.broadcast();
  final _snapshotController = StreamController<AudioEngineSnapshot>.broadcast();

  AudioEngineSnapshot _snapshot = const AudioEngineSnapshot();
  PlaybackTrack? loadedTrack;
  Duration? lastInitialPosition;
  final List<Duration> seekHistory = [];
  int loadCount = 0;
  bool shouldFailLoad = false;

  @override
  Stream<Duration> get positionStream => _positionController.stream;

  @override
  Stream<AudioEngineSnapshot> get snapshotStream => _snapshotController.stream;

  @override
  AudioEngineSnapshot get currentSnapshot => _snapshot;

  void _emit(AudioEngineSnapshot next) {
    _snapshot = next;
    if (!_snapshotController.isClosed) {
      _snapshotController.add(next);
    }
  }

  /// 模拟播放进度推进。
  void emitPosition(Duration pos) {
    _snapshot = _snapshot.copyWith(position: pos);
    if (!_positionController.isClosed) {
      _positionController.add(pos);
    }
  }

  /// 模拟自然播放完成。
  void emitCompleted() {
    _emit(
      _snapshot.copyWith(
        status: PlaybackStatus.completed,
        playing: false,
        position: _snapshot.duration,
      ),
    );
  }

  @override
  Future<Duration?> loadFile(
    PlaybackTrack track, {
    Duration initialPosition = Duration.zero,
  }) async {
    loadCount++;
    if (shouldFailLoad) {
      _emit(
        _snapshot.copyWith(
          status: PlaybackStatus.error,
          playing: false,
          errorMessage: '模拟加载失败',
        ),
      );
      throw StateError('模拟加载失败');
    }
    loadedTrack = track;
    lastInitialPosition = initialPosition;
    _emit(
      AudioEngineSnapshot(
        status: PlaybackStatus.ready,
        playing: false,
        position: initialPosition,
        duration: trackDuration,
        speed: _snapshot.speed,
      ),
    );
    _positionController.add(initialPosition);
    return trackDuration;
  }

  @override
  Future<void> play() async {
    if (_snapshot.status == PlaybackStatus.completed) {
      await seek(Duration.zero);
    }
    _emit(_snapshot.copyWith(status: PlaybackStatus.ready, playing: true));
  }

  @override
  Future<void> pause() async {
    _emit(_snapshot.copyWith(playing: false));
  }

  @override
  Future<void> stop() async {
    loadedTrack = null;
    _emit(
      AudioEngineSnapshot(status: PlaybackStatus.idle, speed: _snapshot.speed),
    );
  }

  @override
  Future<void> seek(Duration position) async {
    var clamped = position.isNegative ? Duration.zero : position;
    if (_snapshot.duration > Duration.zero && clamped > _snapshot.duration) {
      clamped = _snapshot.duration;
    }
    seekHistory.add(clamped);
    _emit(_snapshot.copyWith(position: clamped));
    if (!_positionController.isClosed) {
      _positionController.add(clamped);
    }
  }

  @override
  Future<void> setSpeed(double speed) async {
    _emit(_snapshot.copyWith(speed: clampPlaybackSpeed(speed)));
  }

  @override
  Future<void> dispose() async {
    await _positionController.close();
    await _snapshotController.close();
  }
}
