/// 播放器支持的倍速上下限与常用预设。
const double kMinPlaybackSpeed = 0.5;
const double kMaxPlaybackSpeed = 2.0;
const double kDefaultPlaybackSpeed = 1.0;
const List<double> kPlaybackSpeedPresets = [
  0.5,
  0.75,
  1.0,
  1.25,
  1.5,
  1.75,
  2.0,
];

/// 快退 / 快进默认步长（锁屏控制与播放页共用）。
const Duration kSeekStep = Duration(seconds: 5);

/// 字幕时间轴整体微调范围（±30 秒）与默认步进（0.5 秒）。
const int kMinSubtitleOffsetMs = -30000;
const int kMaxSubtitleOffsetMs = 30000;
const int kSubtitleOffsetStepMs = 500;

/// 将字幕时间偏移限制在合法范围内（单位：毫秒）。
int clampSubtitleOffsetMs(int offsetMs) =>
    offsetMs.clamp(kMinSubtitleOffsetMs, kMaxSubtitleOffsetMs);

/// 将字幕时间偏移格式化为如 `+0.5s`、`-1.0s`、`0.0s`。
String formatSubtitleOffset(int offsetMs) {
  final seconds = offsetMs / 1000.0;
  final sign = offsetMs > 0 ? '+' : '';
  return '$sign${seconds.toStringAsFixed(1)}s';
}

/// 句间跟读停顿模式。
enum SentencePauseMode {
  off('关闭'),
  seconds1_5('停顿 1.5s'),
  seconds3('停顿 3s'),
  matchCue('等时长'),
  autoPause('播完暂停');

  const SentencePauseMode(this.label);

  final String label;

  bool get isEnabled => this != off;

  /// 计算指定句长对应的自动停顿时间；`off` / `autoPause` 返回 `null`。
  Duration? pauseDurationFor(int cueDurationMs) {
    return switch (this) {
      SentencePauseMode.off || SentencePauseMode.autoPause => null,
      SentencePauseMode.seconds1_5 => const Duration(milliseconds: 1500),
      SentencePauseMode.seconds3 => const Duration(seconds: 3),
      SentencePauseMode.matchCue => Duration(
        milliseconds: cueDurationMs.clamp(1000, 10000),
      ),
    };
  }
}

/// 睡眠定时预设。
enum SleepTimerPreset {
  off('关闭', null),
  min15('15 分钟', Duration(minutes: 15)),
  min30('30 分钟', Duration(minutes: 30)),
  min45('45 分钟', Duration(minutes: 45)),
  min60('60 分钟', Duration(minutes: 60)),
  endOfTrack('播完本篇', null);

  const SleepTimerPreset(this.label, this.duration);

  final String label;
  final Duration? duration;

  bool get isActive => this != off;
}

/// 将倍速限制在 [0.5, 2.0] 范围内并保留两位小数。
double clampPlaybackSpeed(double speed) {
  if (speed.isNaN || speed.isInfinite) return kDefaultPlaybackSpeed;
  final clamped = speed.clamp(kMinPlaybackSpeed, kMaxPlaybackSpeed).toDouble();
  return (clamped * 100).round() / 100.0;
}

/// 将时长格式化为 `MM:SS`（超过 1 小时时为 `H:MM:SS`）。
String formatDuration(Duration duration) {
  final totalSeconds = duration.isNegative ? 0 : duration.inSeconds;
  final hours = totalSeconds ~/ 3600;
  final minutes = (totalSeconds % 3600) ~/ 60;
  final seconds = totalSeconds % 60;
  final mm = minutes.toString().padLeft(2, '0');
  final ss = seconds.toString().padLeft(2, '0');
  return hours > 0 ? '$hours:$mm:$ss' : '$mm:$ss';
}

/// 将倍速格式化为易读标签，如 `0.75x`、`1.0x`、`1.5x`。
String formatSpeed(double speed) {
  final clamped = clampPlaybackSpeed(speed);
  final hundredths = (clamped * 100).round();
  return hundredths % 10 == 0
      ? '${clamped.toStringAsFixed(1)}x'
      : '${clamped.toStringAsFixed(2)}x';
}

/// 正在播放的音频曲目描述（与数据库模型解耦，方便后续扩展在线播客来源）。
class PlaybackTrack {
  const PlaybackTrack({
    required this.mediaId,
    required this.title,
    required this.filePath,
    this.cueCount = 0,
  });

  final int mediaId;
  final String title;
  final String filePath;
  final int cueCount;

  @override
  bool operator ==(Object other) =>
      other is PlaybackTrack &&
      other.mediaId == mediaId &&
      other.title == title &&
      other.filePath == filePath &&
      other.cueCount == cueCount;

  @override
  int get hashCode => Object.hash(mediaId, title, filePath, cueCount);
}

/// 播放器生命周期状态。
enum PlaybackStatus { idle, loading, ready, completed, error }

/// 片段循环类型（为 M4 单句循环与 AB 复读预留）。
enum LoopMode { singleCue, abRepeat }

/// 片段循环区间定义（左闭右开 `[start, end)`）。
class LoopRange {
  LoopRange({
    required this.start,
    required this.end,
    required this.mode,
    this.maxRepeats,
  }) {
    if (start.isNegative) {
      throw ArgumentError.value(start, 'start', '循环起点不能为负数');
    }
    if (end <= start) {
      throw ArgumentError.value(end, 'end', '循环终点必须大于起点');
    }
    if (maxRepeats != null && maxRepeats! <= 0) {
      throw ArgumentError.value(maxRepeats, 'maxRepeats', '循环次数必须大于 0');
    }
  }

  /// 创建单句循环区间。
  factory LoopRange.singleCue({
    required Duration start,
    required Duration end,
    int? maxRepeats,
  }) => LoopRange(
    start: start,
    end: end,
    mode: LoopMode.singleCue,
    maxRepeats: maxRepeats,
  );

  /// 创建 AB 复读区间。
  factory LoopRange.abRepeat({
    required Duration start,
    required Duration end,
    int? maxRepeats,
  }) => LoopRange(
    start: start,
    end: end,
    mode: LoopMode.abRepeat,
    maxRepeats: maxRepeats,
  );

  final Duration start;
  final Duration end;
  final LoopMode mode;

  /// 最大重复次数；为 `null` 表示无限循环直到用户手动取消。
  final int? maxRepeats;

  bool contains(Duration position) => position >= start && position < end;

  bool hasReachedEnd(Duration position) => position >= end;

  @override
  bool operator ==(Object other) =>
      other is LoopRange &&
      other.start == start &&
      other.end == end &&
      other.mode == mode &&
      other.maxRepeats == maxRepeats;

  @override
  int get hashCode => Object.hash(start, end, mode, maxRepeats);
}

/// 底层音频引擎的状态快照。
class AudioEngineSnapshot {
  const AudioEngineSnapshot({
    this.status = PlaybackStatus.idle,
    this.playing = false,
    this.position = Duration.zero,
    this.duration = Duration.zero,
    this.speed = kDefaultPlaybackSpeed,
    this.errorMessage,
  });

  final PlaybackStatus status;
  final bool playing;
  final Duration position;
  final Duration duration;
  final double speed;
  final String? errorMessage;

  AudioEngineSnapshot copyWith({
    PlaybackStatus? status,
    bool? playing,
    Duration? position,
    Duration? duration,
    double? speed,
    String? errorMessage,
    bool clearError = false,
  }) {
    return AudioEngineSnapshot(
      status: status ?? this.status,
      playing: playing ?? this.playing,
      position: position ?? this.position,
      duration: duration ?? this.duration,
      speed: speed ?? this.speed,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}
