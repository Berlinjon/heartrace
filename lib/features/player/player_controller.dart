import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/audio/audio_engine.dart';
import '../../core/audio/audio_models.dart';
import '../../core/audio/playback_storage.dart';
import '../../core/subtitle/subtitle_sync.dart';
import 'player_providers.dart';
import 'player_state.dart';

/// 播放器状态控制器：
/// - 管理播放/暂停、拖动进度、快进/快退、0.5–2.0 倍速；
/// - 暴露跨曲目稳定的实时进度流 [positionStream]（供 M3 字幕同步高亮）；
/// - 自动保存并恢复每条音频的上次播放进度与全局倍速；
/// - 内置片段循环（单句循环 / AB 复读）调度逻辑（供 M4 直接接入）。
class PlayerController extends Notifier<PlayerState> {
  static const Duration _saveThrottleStep = Duration(seconds: 2);
  static const Duration _nearEndThreshold = Duration(seconds: 1);

  late AudioEngine _engine;
  late PlaybackStorage _storage;
  late StreamController<Duration> _positionController;
  StreamSubscription<AudioEngineSnapshot>? _snapshotSub;
  StreamSubscription<Duration>? _positionSub;

  int? _activeMediaId;
  Duration _latestPosition = Duration.zero;
  PlaybackStatus _latestStatus = PlaybackStatus.idle;
  int? _lastSavedMediaId;
  int _lastSavedPosMs = -1;
  int _completedLoopCount = 0;
  bool _loopSeeking = false;
  bool _disposed = false;

  /// 稳定的高频实时进度广播流：切歌期间不断开，供 M3 字幕同步高亮订阅。
  Stream<Duration> get positionStream => _positionController.stream;

  void _setState(PlayerState next) {
    _activeMediaId = next.currentTrack?.mediaId;
    _latestPosition = next.position;
    _latestStatus = next.status;
    state = next;
  }

  @override
  PlayerState build() {
    _engine = ref.watch(audioEngineProvider);
    _storage = ref.watch(playbackStorageProvider);
    _positionController = StreamController<Duration>.broadcast();
    _disposed = false;

    _snapshotSub = _engine.snapshotStream.listen(_handleSnapshot);
    _positionSub = _engine.positionStream.listen(_handlePositionTick);

    ref.onDispose(() {
      _disposed = true;
      final mediaId = _activeMediaId;
      if (mediaId != null && _latestStatus != PlaybackStatus.completed) {
        unawaited(_storage.savePosition(mediaId, _latestPosition));
      }
      unawaited(_snapshotSub?.cancel());
      unawaited(_positionSub?.cancel());
      unawaited(_positionController.close());
    });

    final snap = _engine.currentSnapshot;
    _latestPosition = snap.position;
    _latestStatus = snap.status;
    return PlayerState(
      status: snap.status,
      playing: snap.playing,
      position: snap.position,
      duration: snap.duration,
      speed: snap.speed,
      errorMessage: snap.errorMessage,
    );
  }

  void _handleSnapshot(AudioEngineSnapshot snap) {
    if (_disposed) return;
    final previousStatus = state.status;
    _setState(
      state.copyWith(
        status: snap.status,
        playing: snap.playing,
        position: snap.position,
        duration: snap.duration,
        speed: snap.speed,
        errorMessage: snap.errorMessage,
        clearError: snap.errorMessage == null,
      ),
    );

    if (snap.status == PlaybackStatus.completed &&
        previousStatus != PlaybackStatus.completed) {
      final track = state.currentTrack;
      if (track != null) {
        _lastSavedMediaId = track.mediaId;
        _lastSavedPosMs = 0;
        unawaited(_storage.savePosition(track.mediaId, Duration.zero));
      }
    }
  }

  void _handlePositionTick(Duration pos) {
    if (_disposed) return;
    if (!_positionController.isClosed) {
      _positionController.add(pos);
    }
    if (state.position != pos) {
      _setState(state.copyWith(position: pos));
    }

    final track = state.currentTrack;
    if (track != null && state.playing) {
      final shouldSave =
          _lastSavedMediaId != track.mediaId ||
          (pos.inMilliseconds - _lastSavedPosMs).abs() >=
              _saveThrottleStep.inMilliseconds;
      if (shouldSave) {
        _persistPosition(track.mediaId, pos);
      }
    }

    final loop = state.loopRange;
    if (loop != null && state.playing && loop.hasReachedEnd(pos)) {
      unawaited(_onLoopBoundaryReached(loop));
    }
  }

  Future<void> _onLoopBoundaryReached(LoopRange loop) async {
    if (_loopSeeking || _disposed) return;
    _loopSeeking = true;
    try {
      _completedLoopCount++;
      if (loop.maxRepeats != null && _completedLoopCount >= loop.maxRepeats!) {
        _completedLoopCount = 0;
        _setState(state.copyWith(clearLoopRange: true));
        return;
      }
      await _engine.seek(loop.start);
    } finally {
      _loopSeeking = false;
    }
  }

  void _persistPosition(int mediaId, Duration position) {
    _lastSavedMediaId = mediaId;
    _lastSavedPosMs = position.inMilliseconds;
    unawaited(_storage.savePosition(mediaId, position));
  }

  /// 打开并加载一条音频，自动恢复上次进度与倍速偏好。
  Future<void> openTrack(PlaybackTrack track, {bool autoPlay = true}) async {
    final current = state.currentTrack;
    if (current != null &&
        current.mediaId == track.mediaId &&
        state.status != PlaybackStatus.idle &&
        state.status != PlaybackStatus.error) {
      if (autoPlay && !state.playing) {
        await play();
      }
      return;
    }

    // 切歌前先保存上一条音频的当前进度。
    if (current != null && state.status != PlaybackStatus.completed) {
      await _storage.savePosition(current.mediaId, state.position);
    }

    _completedLoopCount = 0;
    final savedPos = await _storage.loadPosition(track.mediaId);
    final savedSpeed = await _storage.loadSpeed();
    final savedSubtitleMode = await _storage.loadSubtitleMode();

    _setState(
      state.copyWith(
        currentTrack: track,
        status: PlaybackStatus.loading,
        playing: false,
        position: savedPos,
        speed: savedSpeed,
        subtitleMode: savedSubtitleMode,
        clearLoopRange: true,
        clearError: true,
      ),
    );

    try {
      final duration = await _engine.loadFile(track, initialPosition: savedPos);
      var effectivePos = savedPos;
      if (duration != null &&
          duration > Duration.zero &&
          savedPos >= duration - _nearEndThreshold) {
        effectivePos = Duration.zero;
        await _engine.seek(Duration.zero);
        await _storage.savePosition(track.mediaId, Duration.zero);
      }
      await _engine.setSpeed(savedSpeed);
      _lastSavedMediaId = track.mediaId;
      _lastSavedPosMs = effectivePos.inMilliseconds;

      if (!_positionController.isClosed) {
        _positionController.add(effectivePos);
      }
      _setState(
        state.copyWith(
          currentTrack: track,
          status: PlaybackStatus.ready,
          position: effectivePos,
          duration: duration ?? state.duration,
          speed: savedSpeed,
          subtitleMode: savedSubtitleMode,
          clearError: true,
        ),
      );

      if (autoPlay) {
        await play();
      }
    } catch (e) {
      _setState(
        state.copyWith(
          status: PlaybackStatus.error,
          playing: false,
          errorMessage: '音频加载失败：$e',
        ),
      );
    }
  }

  Future<void> play() async {
    if (!state.hasTrack) return;
    if (state.status == PlaybackStatus.completed) {
      await _engine.seek(Duration.zero);
    }
    await _engine.play();
  }

  Future<void> pause() async {
    await _engine.pause();
    final track = state.currentTrack;
    if (track != null) {
      _lastSavedMediaId = track.mediaId;
      _lastSavedPosMs = state.position.inMilliseconds;
      await _storage.savePosition(track.mediaId, state.position);
    }
  }

  Future<void> togglePlayPause() => state.playing ? pause() : play();

  Future<void> seek(Duration position) async {
    var target = position.isNegative ? Duration.zero : position;
    if (state.duration > Duration.zero && target > state.duration) {
      target = state.duration;
    }
    await _engine.seek(target);
    if (!_positionController.isClosed) {
      _positionController.add(target);
    }
    _setState(state.copyWith(position: target));
    final track = state.currentTrack;
    if (track != null) {
      _lastSavedMediaId = track.mediaId;
      _lastSavedPosMs = target.inMilliseconds;
      await _storage.savePosition(track.mediaId, target);
    }
  }

  /// 点击任意一句字幕跳转至该句起始时间；若当前处于暂停状态且 [playIfPaused] 为 true，则立即开始播放。
  Future<void> seekToCue(TimedSubtitle cue, {bool playIfPaused = true}) async {
    if (!state.hasTrack) return;
    await seek(cue.start);
    if (playIfPaused && !state.playing) {
      await play();
    }
  }

  /// 切换字幕显示模式（双语 / 仅英 / 仅中 / M4 盲听隐藏）并持久化。
  Future<void> setSubtitleMode(SubtitleDisplayMode mode) async {
    await _storage.saveSubtitleMode(mode);
    _setState(state.copyWith(subtitleMode: mode));
  }

  Future<void> skipBackward([Duration step = kSeekStep]) =>
      seek(state.position - step);

  Future<void> skipForward([Duration step = kSeekStep]) =>
      seek(state.position + step);

  /// 调节播放倍速（限制在 0.5–2.0 之间并持久化）。
  Future<void> setSpeed(double speed) async {
    final clamped = clampPlaybackSpeed(speed);
    await _engine.setSpeed(clamped);
    await _storage.saveSpeed(clamped);
    _setState(state.copyWith(speed: clamped));
  }

  Future<void> stop() async {
    final track = state.currentTrack;
    if (track != null && state.status != PlaybackStatus.completed) {
      await _storage.savePosition(track.mediaId, state.position);
    }
    _completedLoopCount = 0;
    await _engine.stop();
    _setState(
      PlayerState(speed: state.speed, subtitleMode: state.subtitleMode),
    );
  }

  /// 资料库删除音频时调用：清除已存进度，若正是当前曲目则停止播放。
  Future<void> handleMediaDeleted(int mediaId) async {
    await _storage.removePosition(mediaId);
    if (state.currentTrack?.mediaId == mediaId) {
      _completedLoopCount = 0;
      await _engine.stop();
      _setState(
        PlayerState(speed: state.speed, subtitleMode: state.subtitleMode),
      );
    }
  }

  // ---- 以下为 M4 精听片段循环（单句循环 / AB 复读）预留接口 ----

  Future<void> setLoopRange(LoopRange range, {bool seekToStart = true}) async {
    _completedLoopCount = 0;
    _setState(state.copyWith(loopRange: range));
    if (seekToStart) {
      await seek(range.start);
    }
  }

  Future<void> setSingleCueLoop({
    required Duration start,
    required Duration end,
    int? maxRepeats,
    bool seekToStart = true,
  }) => setLoopRange(
    LoopRange.singleCue(start: start, end: end, maxRepeats: maxRepeats),
    seekToStart: seekToStart,
  );

  Future<void> setAbLoop({
    required Duration start,
    required Duration end,
    int? maxRepeats,
    bool seekToStart = true,
  }) => setLoopRange(
    LoopRange.abRepeat(start: start, end: end, maxRepeats: maxRepeats),
    seekToStart: seekToStart,
  );

  void clearLoopRange() {
    _completedLoopCount = 0;
    _setState(state.copyWith(clearLoopRange: true));
  }
}
