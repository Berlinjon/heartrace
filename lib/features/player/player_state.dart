import '../../core/audio/audio_models.dart';
import '../../core/subtitle/subtitle_sync.dart';

/// 播放器 UI 与业务层共享的不可变状态。
class PlayerState {
  const PlayerState({
    this.currentTrack,
    this.status = PlaybackStatus.idle,
    this.playing = false,
    this.position = Duration.zero,
    this.duration = Duration.zero,
    this.speed = kDefaultPlaybackSpeed,
    this.subtitleMode = SubtitleDisplayMode.bilingual,
    this.loopRange,
    this.abStart,
    this.singleCueMaxRepeats,
    this.errorMessage,
  });

  final PlaybackTrack? currentTrack;
  final PlaybackStatus status;
  final bool playing;
  final Duration position;
  final Duration duration;
  final double speed;

  /// 当前字幕显示模式（双语 / 仅英 / 仅中 / M4 盲听隐藏）。
  final SubtitleDisplayMode subtitleMode;

  /// 当前生效的片段循环区间（单句循环 / AB 复读）。
  final LoopRange? loopRange;

  /// AB 复读待设 B 点时的临时 A 点位置。
  final Duration? abStart;

  /// 单句循环次数偏好：`null` 表示无限循环，否则为固定次数（如 3 / 5）。
  final int? singleCueMaxRepeats;

  final String? errorMessage;

  bool get hasTrack => currentTrack != null;

  bool get isLoading => status == PlaybackStatus.loading;

  bool get isSingleCueLooping => loopRange?.mode == LoopMode.singleCue;

  bool get isAbRepeating => loopRange?.mode == LoopMode.abRepeat;

  bool get hasAbPendingA => abStart != null && !isAbRepeating;

  double get progress {
    if (duration.inMilliseconds <= 0) return 0;
    return (position.inMilliseconds / duration.inMilliseconds).clamp(0.0, 1.0);
  }

  PlayerState copyWith({
    PlaybackTrack? currentTrack,
    bool clearTrack = false,
    PlaybackStatus? status,
    bool? playing,
    Duration? position,
    Duration? duration,
    double? speed,
    SubtitleDisplayMode? subtitleMode,
    LoopRange? loopRange,
    bool clearLoopRange = false,
    Duration? abStart,
    bool clearAbStart = false,
    int? singleCueMaxRepeats,
    bool clearSingleCueMaxRepeats = false,
    String? errorMessage,
    bool clearError = false,
  }) {
    return PlayerState(
      currentTrack: clearTrack ? null : (currentTrack ?? this.currentTrack),
      status: status ?? this.status,
      playing: playing ?? this.playing,
      position: position ?? this.position,
      duration: duration ?? this.duration,
      speed: speed ?? this.speed,
      subtitleMode: subtitleMode ?? this.subtitleMode,
      loopRange: clearLoopRange ? null : (loopRange ?? this.loopRange),
      abStart: clearAbStart ? null : (abStart ?? this.abStart),
      singleCueMaxRepeats: clearSingleCueMaxRepeats
          ? null
          : (singleCueMaxRepeats ?? this.singleCueMaxRepeats),
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}
