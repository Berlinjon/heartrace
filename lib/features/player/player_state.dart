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
    this.subtitleOffsetMs = 0,
    this.hideChineseSpoiler = false,
    this.clozeMode = false,
    this.sentencePauseMode = SentencePauseMode.off,
    this.isSentencePausing = false,
    this.sleepTimerPreset = SleepTimerPreset.off,
    this.sleepTimerRemaining,
    this.loopRange,
    this.abStart,
    this.singleCueMaxRepeats,
    this.favoritesOnlyMode = false,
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

  /// 当前音频的字幕整体时间偏移（毫秒）：正值延后字幕，负值提前字幕。
  final int subtitleOffsetMs;

  /// 双语模式下是否默认隐藏中文译文（点按单句揭晓，防剧透）。
  final bool hideChineseSpoiler;

  /// 是否开启关键词挖空 / 听写模式。
  final bool clozeMode;

  /// 句间跟读停顿模式。
  final SentencePauseMode sentencePauseMode;

  /// 是否正处于句间跟读定时停顿倒计时中。
  final bool isSentencePausing;

  /// 睡眠定时预设。
  final SleepTimerPreset sleepTimerPreset;

  /// 睡眠定时剩余倒计时（仅定时长预设有效；关闭或播完本篇为 `null`）。
  final Duration? sleepTimerRemaining;

  /// 当前生效的片段循环区间（单句循环 / AB 复读）。
  final LoopRange? loopRange;

  /// AB 复读待设 B 点时的临时 A 点位置。
  final Duration? abStart;

  /// 单句循环次数偏好：`null` 表示无限循环，否则为固定次数（如 3 / 5）。
  final int? singleCueMaxRepeats;

  /// 是否开启「仅播难句模式」（仅在当前音频已收藏的难句间跳转循环）。
  final bool favoritesOnlyMode;

  final String? errorMessage;

  bool get hasTrack => currentTrack != null;

  bool get isLoading => status == PlaybackStatus.loading;

  bool get isSingleCueLooping => loopRange?.mode == LoopMode.singleCue;

  bool get isAbRepeating => loopRange?.mode == LoopMode.abRepeat;

  bool get hasAbPendingA => abStart != null && !isAbRepeating;

  bool get hasSleepTimer => sleepTimerPreset.isActive;

  bool get hasAnyToolActive =>
      sentencePauseMode.isEnabled ||
      sleepTimerPreset.isActive ||
      subtitleOffsetMs != 0;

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
    int? subtitleOffsetMs,
    bool? hideChineseSpoiler,
    bool? clozeMode,
    SentencePauseMode? sentencePauseMode,
    bool? isSentencePausing,
    SleepTimerPreset? sleepTimerPreset,
    Duration? sleepTimerRemaining,
    bool clearSleepTimerRemaining = false,
    LoopRange? loopRange,
    bool clearLoopRange = false,
    Duration? abStart,
    bool clearAbStart = false,
    int? singleCueMaxRepeats,
    bool clearSingleCueMaxRepeats = false,
    bool? favoritesOnlyMode,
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
      subtitleOffsetMs: subtitleOffsetMs ?? this.subtitleOffsetMs,
      hideChineseSpoiler: hideChineseSpoiler ?? this.hideChineseSpoiler,
      clozeMode: clozeMode ?? this.clozeMode,
      sentencePauseMode: sentencePauseMode ?? this.sentencePauseMode,
      isSentencePausing: isSentencePausing ?? this.isSentencePausing,
      sleepTimerPreset: sleepTimerPreset ?? this.sleepTimerPreset,
      sleepTimerRemaining: clearSleepTimerRemaining
          ? null
          : (sleepTimerRemaining ?? this.sleepTimerRemaining),
      loopRange: clearLoopRange ? null : (loopRange ?? this.loopRange),
      abStart: clearAbStart ? null : (abStart ?? this.abStart),
      singleCueMaxRepeats: clearSingleCueMaxRepeats
          ? null
          : (singleCueMaxRepeats ?? this.singleCueMaxRepeats),
      favoritesOnlyMode: favoritesOnlyMode ?? this.favoritesOnlyMode,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}
