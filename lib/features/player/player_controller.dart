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
/// - 自动保存并恢复每条音频的上次播放进度、全局倍速与字幕显示模式；
/// - 提供核心精听控制：单句循环（无限 / 固定次数）、上一句/下一句、AB 复读三击交互与一键盲听。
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
  SubtitleDisplayMode _lastVisibleSubtitleMode = SubtitleDisplayMode.bilingual;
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
      final loop = state.loopRange;
      if (loop != null) {
        unawaited(_onLoopBoundaryReached(loop, resumeAfterLoop: true));
        return;
      }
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

  Future<void> _onLoopBoundaryReached(
    LoopRange loop, {
    bool resumeAfterLoop = false,
  }) async {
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
      if (resumeAfterLoop && !_disposed) {
        await _engine.play();
      }
    } finally {
      _loopSeeking = false;
    }
  }

  void _persistPosition(int mediaId, Duration position) {
    _lastSavedMediaId = mediaId;
    _lastSavedPosMs = position.inMilliseconds;
    unawaited(_storage.savePosition(mediaId, position));
  }

  Duration _safeCueEnd(TimedSubtitle cue, {TimedSubtitle? nextCue}) {
    if (cue.endMs > cue.startMs) return cue.end;
    if (nextCue != null && nextCue.startMs > cue.startMs) return nextCue.start;
    if (state.duration > cue.start) return state.duration;
    return cue.start + const Duration(seconds: 3);
  }

  /// 打开并加载一条音频，默认自动恢复上次进度、倍速与字幕显示模式偏好；
  /// 若传入 [startPosition]（如从收藏原声回跳），则优先跳至该位置并清除旧循环区间。
  Future<void> openTrack(
    PlaybackTrack track, {
    bool autoPlay = true,
    Duration? startPosition,
  }) async {
    final current = state.currentTrack;
    if (current != null &&
        current.mediaId == track.mediaId &&
        state.status != PlaybackStatus.idle &&
        state.status != PlaybackStatus.error) {
      if (startPosition != null) {
        clearLoopRange();
        await seek(startPosition);
      }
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
    final targetPos =
        startPosition ?? await _storage.loadPosition(track.mediaId);
    final savedSpeed = await _storage.loadSpeed();
    final savedSubtitleMode = await _storage.loadSubtitleMode();
    if (!savedSubtitleMode.isHidden) {
      _lastVisibleSubtitleMode = savedSubtitleMode;
    }

    _setState(
      state.copyWith(
        currentTrack: track,
        status: PlaybackStatus.loading,
        playing: false,
        position: targetPos,
        speed: savedSpeed,
        subtitleMode: savedSubtitleMode,
        clearLoopRange: true,
        clearAbStart: true,
        clearError: true,
      ),
    );

    try {
      final duration = await _engine.loadFile(
        track,
        initialPosition: targetPos,
      );
      var effectivePos = targetPos;
      if (startPosition == null &&
          duration != null &&
          duration > Duration.zero &&
          targetPos >= duration - _nearEndThreshold) {
        effectivePos = Duration.zero;
        await _engine.seek(Duration.zero);
        await _storage.savePosition(track.mediaId, Duration.zero);
      } else if (duration != null &&
          duration > Duration.zero &&
          effectivePos > duration) {
        effectivePos = duration;
        await _engine.seek(duration);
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
          errorMessage: _formatLoadError(e),
        ),
      );
    }
  }

  String _formatLoadError(Object error) {
    final text = error.toString().toLowerCase();
    if (text.contains('no such file') ||
        text.contains('cannot open file') ||
        text.contains('not found') ||
        text.contains('enoent')) {
      return '音频加载失败：找不到本地音频文件，可能已被移除';
    }
    if (text.contains('format') ||
        text.contains('codec') ||
        text.contains('unrecognized') ||
        text.contains('corrupt') ||
        text.contains('source error')) {
      return '音频加载失败：文件可能已损坏或格式不受支持';
    }
    return '音频加载失败，请确认文件完整后重试';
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
  /// 若单句循环处于开启状态，自动把循环区间切换到新句子。
  Future<void> seekToCue(
    TimedSubtitle cue, {
    bool playIfPaused = true,
    TimedSubtitle? nextCue,
  }) async {
    if (!state.hasTrack) return;
    if (state.isSingleCueLooping) {
      _completedLoopCount = 0;
      _setState(
        state.copyWith(
          loopRange: LoopRange.singleCue(
            start: cue.start,
            end: _safeCueEnd(cue, nextCue: nextCue),
            maxRepeats: state.singleCueMaxRepeats,
          ),
          clearAbStart: true,
        ),
      );
    }
    await seek(cue.start);
    if (playIfPaused && !state.playing) {
      await play();
    }
  }

  /// 跳到上一句起始时间（首句不越界）；若开启单句循环则同步更新循环区间。
  Future<void> previousCue(List<TimedSubtitle> cues) async {
    if (!state.hasTrack || cues.isEmpty) return;
    final currentIdx = findActiveCueIndex(cues, state.position.inMilliseconds);
    final targetIdx = currentIdx <= 0 ? 0 : currentIdx - 1;
    final next = targetIdx + 1 < cues.length ? cues[targetIdx + 1] : null;
    await seekToCue(cues[targetIdx], nextCue: next);
  }

  /// 跳到下一句起始时间（末句不越界）；若开启单句循环则同步更新循环区间。
  Future<void> nextCue(List<TimedSubtitle> cues) async {
    if (!state.hasTrack || cues.isEmpty) return;
    final currentIdx = findActiveCueIndex(cues, state.position.inMilliseconds);
    final targetIdx = currentIdx < 0
        ? 0
        : (currentIdx >= cues.length - 1 ? cues.length - 1 : currentIdx + 1);
    final next = targetIdx + 1 < cues.length ? cues[targetIdx + 1] : null;
    await seekToCue(cues[targetIdx], nextCue: next);
  }

  /// 一键开关当前句循环；开启时若进度不在当前句内则自动跳至句首并开始播放。
  Future<void> toggleSingleCueLoop(List<TimedSubtitle> cues) async {
    if (!state.hasTrack || cues.isEmpty) return;
    if (state.isSingleCueLooping) {
      clearLoopRange();
      return;
    }
    final activeIdx = findActiveCueIndex(cues, state.position.inMilliseconds);
    final targetIdx = activeIdx < 0 ? 0 : activeIdx;
    final cue = cues[targetIdx];
    final end = _safeCueEnd(
      cue,
      nextCue: targetIdx + 1 < cues.length ? cues[targetIdx + 1] : null,
    );
    final outsideRange = state.position < cue.start || state.position >= end;
    await setSingleCueLoop(
      start: cue.start,
      end: end,
      maxRepeats: state.singleCueMaxRepeats,
      seekToStart: outsideRange,
    );
    if (!state.playing) {
      await play();
    }
  }

  /// 设置单句循环次数（`null` 表示无限，或 3 / 5 等正整数）；若单句循环正在生效则立即应用。
  void setSingleCueMaxRepeats(int? maxRepeats) {
    if (maxRepeats != null && maxRepeats <= 0) {
      throw ArgumentError.value(maxRepeats, 'maxRepeats', '循环次数必须大于 0');
    }
    final currentLoop = state.loopRange;
    if (currentLoop != null && currentLoop.mode == LoopMode.singleCue) {
      _completedLoopCount = 0;
      _setState(
        state.copyWith(
          singleCueMaxRepeats: maxRepeats,
          clearSingleCueMaxRepeats: maxRepeats == null,
          loopRange: LoopRange.singleCue(
            start: currentLoop.start,
            end: currentLoop.end,
            maxRepeats: maxRepeats,
          ),
        ),
      );
      return;
    }
    _setState(
      state.copyWith(
        singleCueMaxRepeats: maxRepeats,
        clearSingleCueMaxRepeats: maxRepeats == null,
      ),
    );
  }

  /// AB 复读三击交互：第 1 次设 A 点，第 2 次设 B 点并立即开始循环，第 3 次取消。
  Future<void> handleAbRepeatTap() async {
    if (!state.hasTrack) return;
    if (state.isAbRepeating) {
      clearLoopRange();
      return;
    }
    final pendingA = state.abStart;
    if (pendingA == null) {
      _completedLoopCount = 0;
      _setState(state.copyWith(abStart: state.position, clearLoopRange: true));
      return;
    }

    final pointB = state.position;
    final start = pendingA <= pointB ? pendingA : pointB;
    var end = pendingA <= pointB ? pointB : pendingA;
    if (end <= start) {
      if (state.duration > start) {
        final extended = start + const Duration(seconds: 3);
        end = extended > state.duration ? state.duration : extended;
      } else {
        _setState(state.copyWith(clearAbStart: true));
        return;
      }
    }

    await setAbLoop(start: start, end: end, seekToStart: true);
    if (!state.playing) {
      await play();
    }
  }

  /// 切换字幕显示模式（双语 / 仅英 / 仅中 / 盲听隐藏）并持久化。
  Future<void> setSubtitleMode(SubtitleDisplayMode mode) async {
    if (!mode.isHidden) {
      _lastVisibleSubtitleMode = mode;
    }
    await _storage.saveSubtitleMode(mode);
    _setState(state.copyWith(subtitleMode: mode));
  }

  /// 一键盲听开关：在隐藏字幕与之前选择的可见字幕模式之间无缝切换。
  Future<void> toggleBlindListening() async {
    if (state.subtitleMode.isHidden) {
      await setSubtitleMode(_lastVisibleSubtitleMode);
    } else {
      _lastVisibleSubtitleMode = state.subtitleMode;
      await setSubtitleMode(SubtitleDisplayMode.hidden);
    }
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
      PlayerState(
        speed: state.speed,
        subtitleMode: state.subtitleMode,
        singleCueMaxRepeats: state.singleCueMaxRepeats,
      ),
    );
  }

  /// 资料库删除音频时调用：清除已存进度，若正是当前曲目则停止播放。
  Future<void> handleMediaDeleted(int mediaId) async {
    await _storage.removePosition(mediaId);
    if (state.currentTrack?.mediaId == mediaId) {
      _completedLoopCount = 0;
      await _engine.stop();
      _setState(
        PlayerState(
          speed: state.speed,
          subtitleMode: state.subtitleMode,
          singleCueMaxRepeats: state.singleCueMaxRepeats,
        ),
      );
    }
  }

  // ---- 片段循环底层接口（单句循环 / AB 复读共用） ----

  Future<void> setLoopRange(LoopRange range, {bool seekToStart = true}) async {
    _completedLoopCount = 0;
    _setState(state.copyWith(loopRange: range, clearAbStart: true));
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
    _setState(state.copyWith(clearLoopRange: true, clearAbStart: true));
  }
}
