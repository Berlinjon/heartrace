import 'package:shared_preferences/shared_preferences.dart';

import '../subtitle/subtitle_sync.dart';
import 'audio_models.dart';

/// 播放状态持久化接口：保存每条音频的上次播放进度、字幕时间偏移、全局倍速与字幕显示模式偏好。
abstract class PlaybackStorage {
  Future<Duration> loadPosition(int mediaId);

  Future<void> savePosition(int mediaId, Duration position);

  Future<void> removePosition(int mediaId);

  Future<Map<int, int>> loadAllPositions();

  Future<void> saveDuration(int mediaId, Duration duration);

  Future<void> removeDuration(int mediaId);

  Future<Map<int, int>> loadAllDurations();

  Future<int> loadSubtitleOffsetMs(int mediaId);

  Future<void> saveSubtitleOffsetMs(int mediaId, int offsetMs);

  Future<void> removeSubtitleOffsetMs(int mediaId);

  Future<Map<int, int>> loadLastPlayedTimestamps();

  Future<void> recordLastPlayed(int mediaId, DateTime at);

  Future<void> removeLastPlayed(int mediaId);

  Future<double> loadSpeed();

  Future<void> saveSpeed(double speed);

  Future<SubtitleDisplayMode> loadSubtitleMode();

  Future<void> saveSubtitleMode(SubtitleDisplayMode mode);
}

/// 基于 SharedPreferences 的默认持久化实现。
class SharedPreferencesPlaybackStorage implements PlaybackStorage {
  SharedPreferencesPlaybackStorage(this._prefs);

  final SharedPreferences _prefs;

  static const _positionPrefix = 'playback_pos_ms_';
  static const _durationPrefix = 'playback_dur_ms_';
  static const _subtitleOffsetPrefix = 'subtitle_offset_ms_';
  static const _lastPlayedPrefix = 'playback_last_played_ms_';
  static const _speedKey = 'playback_speed';
  static const _subtitleModeKey = 'subtitle_display_mode';

  @override
  Future<Duration> loadPosition(int mediaId) async {
    final ms = _prefs.getInt('$_positionPrefix$mediaId') ?? 0;
    return ms > 0 ? Duration(milliseconds: ms) : Duration.zero;
  }

  @override
  Future<void> savePosition(int mediaId, Duration position) async {
    final ms = position.isNegative ? 0 : position.inMilliseconds;
    await _prefs.setInt('$_positionPrefix$mediaId', ms);
  }

  @override
  Future<void> removePosition(int mediaId) async {
    await _prefs.remove('$_positionPrefix$mediaId');
  }

  @override
  Future<Map<int, int>> loadAllPositions() async {
    final result = <int, int>{};
    for (final key in _prefs.getKeys()) {
      if (!key.startsWith(_positionPrefix)) continue;
      final id = int.tryParse(key.substring(_positionPrefix.length));
      final ms = _prefs.getInt(key);
      if (id != null && ms != null && ms > 0) {
        result[id] = ms;
      }
    }
    return result;
  }

  @override
  Future<void> saveDuration(int mediaId, Duration duration) async {
    final ms = duration.inMilliseconds;
    if (ms <= 0) return;
    await _prefs.setInt('$_durationPrefix$mediaId', ms);
  }

  @override
  Future<void> removeDuration(int mediaId) async {
    await _prefs.remove('$_durationPrefix$mediaId');
  }

  @override
  Future<Map<int, int>> loadAllDurations() async {
    final result = <int, int>{};
    for (final key in _prefs.getKeys()) {
      if (!key.startsWith(_durationPrefix)) continue;
      final id = int.tryParse(key.substring(_durationPrefix.length));
      final ms = _prefs.getInt(key);
      if (id != null && ms != null && ms > 0) {
        result[id] = ms;
      }
    }
    return result;
  }

  @override
  Future<int> loadSubtitleOffsetMs(int mediaId) async {
    final raw = _prefs.getInt('$_subtitleOffsetPrefix$mediaId') ?? 0;
    return clampSubtitleOffsetMs(raw);
  }

  @override
  Future<void> saveSubtitleOffsetMs(int mediaId, int offsetMs) async {
    final clamped = clampSubtitleOffsetMs(offsetMs);
    if (clamped == 0) {
      await _prefs.remove('$_subtitleOffsetPrefix$mediaId');
    } else {
      await _prefs.setInt('$_subtitleOffsetPrefix$mediaId', clamped);
    }
  }

  @override
  Future<void> removeSubtitleOffsetMs(int mediaId) async {
    await _prefs.remove('$_subtitleOffsetPrefix$mediaId');
  }

  @override
  Future<Map<int, int>> loadLastPlayedTimestamps() async {
    final result = <int, int>{};
    for (final key in _prefs.getKeys()) {
      if (!key.startsWith(_lastPlayedPrefix)) continue;
      final id = int.tryParse(key.substring(_lastPlayedPrefix.length));
      final ts = _prefs.getInt(key);
      if (id != null && ts != null && ts > 0) {
        result[id] = ts;
      }
    }
    return result;
  }

  @override
  Future<void> recordLastPlayed(int mediaId, DateTime at) async {
    await _prefs.setInt(
      '$_lastPlayedPrefix$mediaId',
      at.millisecondsSinceEpoch,
    );
  }

  @override
  Future<void> removeLastPlayed(int mediaId) async {
    await _prefs.remove('$_lastPlayedPrefix$mediaId');
  }

  @override
  Future<double> loadSpeed() async {
    final raw = _prefs.getDouble(_speedKey);
    if (raw == null) return kDefaultPlaybackSpeed;
    return clampPlaybackSpeed(raw);
  }

  @override
  Future<void> saveSpeed(double speed) async {
    await _prefs.setDouble(_speedKey, clampPlaybackSpeed(speed));
  }

  @override
  Future<SubtitleDisplayMode> loadSubtitleMode() async {
    return SubtitleDisplayMode.fromStorageKey(
      _prefs.getString(_subtitleModeKey),
    );
  }

  @override
  Future<void> saveSubtitleMode(SubtitleDisplayMode mode) async {
    await _prefs.setString(_subtitleModeKey, mode.storageKey);
  }
}

/// 内存存储实现（供单元测试及降级场景使用）。
class InMemoryPlaybackStorage implements PlaybackStorage {
  final Map<int, Duration> _positions = {};
  final Map<int, Duration> _durations = {};
  final Map<int, int> _subtitleOffsets = {};
  final Map<int, int> _lastPlayed = {};
  double _speed = kDefaultPlaybackSpeed;
  SubtitleDisplayMode _subtitleMode = SubtitleDisplayMode.bilingual;

  @override
  Future<Duration> loadPosition(int mediaId) async =>
      _positions[mediaId] ?? Duration.zero;

  @override
  Future<void> savePosition(int mediaId, Duration position) async {
    _positions[mediaId] = position.isNegative ? Duration.zero : position;
  }

  @override
  Future<void> removePosition(int mediaId) async {
    _positions.remove(mediaId);
  }

  @override
  Future<Map<int, int>> loadAllPositions() async => {
    for (final entry in _positions.entries)
      if (entry.value.inMilliseconds > 0) entry.key: entry.value.inMilliseconds,
  };

  @override
  Future<void> saveDuration(int mediaId, Duration duration) async {
    if (duration.inMilliseconds > 0) {
      _durations[mediaId] = duration;
    }
  }

  @override
  Future<void> removeDuration(int mediaId) async {
    _durations.remove(mediaId);
  }

  @override
  Future<Map<int, int>> loadAllDurations() async => {
    for (final entry in _durations.entries)
      if (entry.value.inMilliseconds > 0) entry.key: entry.value.inMilliseconds,
  };

  @override
  Future<int> loadSubtitleOffsetMs(int mediaId) async =>
      _subtitleOffsets[mediaId] ?? 0;

  @override
  Future<void> saveSubtitleOffsetMs(int mediaId, int offsetMs) async {
    final clamped = clampSubtitleOffsetMs(offsetMs);
    if (clamped == 0) {
      _subtitleOffsets.remove(mediaId);
    } else {
      _subtitleOffsets[mediaId] = clamped;
    }
  }

  @override
  Future<void> removeSubtitleOffsetMs(int mediaId) async {
    _subtitleOffsets.remove(mediaId);
  }

  @override
  Future<Map<int, int>> loadLastPlayedTimestamps() async =>
      Map<int, int>.unmodifiable(_lastPlayed);

  @override
  Future<void> recordLastPlayed(int mediaId, DateTime at) async {
    _lastPlayed[mediaId] = at.millisecondsSinceEpoch;
  }

  @override
  Future<void> removeLastPlayed(int mediaId) async {
    _lastPlayed.remove(mediaId);
  }

  @override
  Future<double> loadSpeed() async => _speed;

  @override
  Future<void> saveSpeed(double speed) async {
    _speed = clampPlaybackSpeed(speed);
  }

  @override
  Future<SubtitleDisplayMode> loadSubtitleMode() async => _subtitleMode;

  @override
  Future<void> saveSubtitleMode(SubtitleDisplayMode mode) async {
    _subtitleMode = mode;
  }
}
