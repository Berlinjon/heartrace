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

  /// 当前生效的片段循环区间（为 M4 单句循环 / AB 复读预留）。
  final LoopRange? loopRange;

  final String? errorMessage;

  bool get hasTrack => currentTrack != null;

  bool get isLoading => status == PlaybackStatus.loading;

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
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}
