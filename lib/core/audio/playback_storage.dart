import 'package:shared_preferences/shared_preferences.dart';

import '../subtitle/subtitle_sync.dart';
import 'audio_models.dart';

/// 播放状态持久化接口：保存每条音频的上次播放进度、全局倍速与字幕显示模式偏好。
abstract class PlaybackStorage {
  Future<Duration> loadPosition(int mediaId);

  Future<void> savePosition(int mediaId, Duration position);

  Future<void> removePosition(int mediaId);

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
